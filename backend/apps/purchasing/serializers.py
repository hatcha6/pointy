from decimal import ROUND_HALF_UP, Decimal

from django.contrib.contenttypes.models import ContentType
from django.db import transaction
from django.db.models import Manager, Sum
from rest_framework import serializers

from apps.documents.serializers import DocumentLifecycleFields
from apps.balances.opening import OpeningBalanceField, write_opening_balance
from apps.attachments.models import Attachment
from apps.attachments.serializers import AttachmentSummarySerializer
from apps.catalog.models import ProductVariant
from apps.core.period_lock import assert_period_open
from apps.inventory import tracking
from apps.inventory.identity import IdentifierKind, check_identifier
from apps.catalog.services import preload_line_variants
from apps.catalog.units import (
    UnitConversionError,
    prime_base_unit_from_cache,
    resolve_unit,
    unit_label_for,
    validate_quantity as validate_unit_quantity,
)
from apps.discounts.cache import preview_with_cache
from apps.discounts.models import AppliedDiscount, DiscountRule, normalize_coupon_code
from apps.discounts.services import (
    DiscountContext,
    DiscountEngine,
    DiscountLineInput,
    allocate_discount_amount,
    rounding_metadata_payload,
)
from django.utils import timezone

from apps.fx import currencies as fx_currencies

from . import currency as purchase_currency
from .cost_guard import block_thresholds, find_cost_anomalies, warn_thresholds
from .unit_costs import cost_string, quantize_cost
from .planned_capture import planned_capture_from_line_attrs
from .models import (
    prime_supplier_balances,
    PurchaseLine,
    PurchaseOrder,
    PurchaseOrderAdjustment,
    PurchaseOrderAdjustmentLine,
    PurchaseOrderAdjustmentReplacementLine,
    PurchaseOrderAuditEvent,
    PurchaseOrderLandedCostEntry,
    PurchaseReceipt,
    PurchaseReceiptLine,
    Supplier,
    SupplierCredit,
    SupplierPayment,
)
from .services import (
    adjust_purchase_order_items,
    create_supplier_payment,
    latest_purchase_line_for_variant,
    previous_purchase_lines_for,
    purchase_adjustment_line_amount,
    purchase_order_is_editable,
    save_purchase_order_with_lines,
    validate_purchase_order_adjustment_allowed,
)


def _quantity_read_field():
    """A read-only purchase quantity: decimal (fractional units transact in
    fractions), 3dp like stock quantities."""
    return serializers.DecimalField(max_digits=12, decimal_places=3, read_only=True)


def _quantity_input_field(**kwargs):
    """A writable purchase quantity (line entry, receiving, adjustments)."""
    return serializers.DecimalField(max_digits=12, decimal_places=3, **kwargs)


class UnitCostField(serializers.DecimalField):
    """A purchase unit cost: a rate to six places, not money to two.

    Accepts the places a divided total needs — 58.00 over fifteen is
    3.866667, and a two-place field could only take 3.87, which saved the
    order as 58.05 — and renders without the trailing zeros, so an ordinary
    cost still reads "12.50". See ``apps.purchasing.unit_costs``.
    """

    def __init__(self, **kwargs):
        kwargs.setdefault("max_digits", 18)
        kwargs.setdefault("decimal_places", 6)
        super().__init__(**kwargs)

    def to_representation(self, value):
        return None if value is None else cost_string(value)


class SupplierListSerializer(serializers.ListSerializer):
    """Batches the accounting-balance lookups for a whole page of suppliers, so
    the list costs 3 queries instead of 6 per row."""

    def to_representation(self, data):
        # Materialise first (mirroring DRF's own Manager handling) and hand the
        # same list to the parent, so it serializes the instances we primed
        # rather than re-querying and getting cold ones.
        rows = data.all() if isinstance(data, Manager) else data
        if not isinstance(rows, list):
            rows = list(rows)
        prime_supplier_balances(rows)
        return super().to_representation(rows)


class SupplierSerializer(serializers.ModelSerializer):
    # What the shop owed this supplier — or was owed — the day it started
    # keeping their account here. Create only; written as a balance entry in
    # the same transaction (``apps.balances``). Later changes are adjustments.
    opening_balance = OpeningBalanceField(
        permission="balances.add_supplierbalanceentry"
    )
    payable_balance = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    credit_balance = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    net_balance = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    total_bought = serializers.SerializerMethodField()
    purchase_count = serializers.SerializerMethodField()

    class Meta:
        model = Supplier
        list_serializer_class = SupplierListSerializer
        fields = [
            "id",
            "name",
            "contact_name",
            "phone",
            "email",
            "address",
            "notes",
            "is_active",
            "opening_balance",
            "payable_balance",
            "credit_balance",
            "net_balance",
            "total_bought",
            "purchase_count",
            "created_at",
            "updated_at",
        ]
        read_only_fields = (
            "id",
            "payable_balance",
            "credit_balance",
            "net_balance",
            "total_bought",
            "purchase_count",
            "created_at",
            "updated_at",
        )

    @transaction.atomic
    def create(self, validated_data):
        opening = validated_data.pop("opening_balance", None)
        supplier = super().create(validated_data)
        if opening:
            from apps.balances.suppliers import create_supplier_entry

            write_opening_balance(
                create_supplier_entry,
                opening,
                request=self.context.get("request"),
                supplier=supplier,
            )
            # Primed before the balance existed would state it as zero.
            for cached in ("_payable_balance", "_credit_balance"):
                supplier.__dict__.pop(cached, None)
        return supplier

    def update(self, instance, validated_data):
        validated_data.pop("opening_balance", None)
        return super().update(instance, validated_data)

    def to_representation(self, supplier):
        # A lone supplier (retrieve/create/update) still reads three balance
        # fields backed by two properties, so prime it too: 3 queries, not 6.
        # ``SupplierListSerializer`` primes the whole page first, making this a
        # no-op for list rows.
        if getattr(supplier, "_payable_balance", None) is None:
            prime_supplier_balances([supplier])
        return super().to_representation(supplier)

    def get_total_bought(self, supplier):
        # Prefer the queryset annotation (supplier list); fall back to a direct
        # aggregate for un-annotated instances (e.g. create/update responses).
        if hasattr(supplier, "purchases_total"):
            total = supplier.purchases_total
        else:
            total = supplier.purchase_orders.exclude(
                status=PurchaseOrder.Status.CANCELLED,
            ).aggregate(total=Sum("total"))["total"]
        return money_string(total or Decimal("0.00"))

    def get_purchase_count(self, supplier):
        if hasattr(supplier, "purchases_count"):
            return supplier.purchases_count
        return supplier.purchase_orders.exclude(
            status=PurchaseOrder.Status.CANCELLED,
        ).count()


class PurchaseLineListSerializer(serializers.ListSerializer):
    """Batches the previous-purchase-cost lookup for a whole order's lines, so a
    purchase-order payload costs 2 queries instead of 1 per line."""

    def to_representation(self, data):
        # Materialise first (mirroring DRF's own Manager handling) and hand the
        # same list to the parent, so it serializes the instances we primed.
        rows = data.all() if isinstance(data, Manager) else data
        if not isinstance(rows, list):
            rows = list(rows)
        # The primer itself decides what is worth a query: annotated rows cost
        # nothing to fill, and it leaves a lone un-annotated line to the cold
        # path (one lookup, cheaper than the primer's two).
        self.child.prime_previous_unit_costs(rows)
        return super().to_representation(rows)


def prime_line_variants_into_context(context, lines):
    """Load every line's variant (with its product) in one query and park the
    map in the serializer ``context`` for ``_PurchaseLineVariantField``.

    Ids that do not resolve are left out, so the field's own lookup produces
    the ordinary "does not exist" error for them. A no-op when the map is
    already there (a caller may prime it itself)."""
    if not isinstance(lines, list) or "_purchase_variants_by_id" in context:
        return
    ids = set()
    for line in lines:
        raw = line.get("variant") if isinstance(line, dict) else None
        try:
            ids.add(int(raw))
        except (TypeError, ValueError):
            continue
    if ids:
        context["_purchase_variants_by_id"] = ProductVariant.objects.select_related(
            "product"
        ).in_bulk(ids)


class _PurchaseLineVariantField(serializers.PrimaryKeyRelatedField):
    """``variant`` resolved from a per-request map when the order serializer
    has pre-loaded every line's variant (see
    ``PurchaseOrderSerializer.to_internal_value``); one query for the document
    instead of one per line. Falls back to the ordinary lookup for a lone
    line or a caller that did not prime the map."""

    def to_internal_value(self, data):
        primed = self.context.get("_purchase_variants_by_id")
        if primed is not None:
            try:
                key = int(data)
            except (TypeError, ValueError):
                key = None
            if key in primed:
                return primed[key]
        return super().to_internal_value(data)


class ReceiptUnitCaptureSerializer(serializers.Serializer):
    """One identified article, as the receiver scanned or typed it.

    Everything but ``code`` is optional, and ``code`` itself is optional too —
    a blank row is a placeholder the shop owes an identifier for, which is what
    ``serialized_capture_later_allowed`` buys.
    """

    code = serializers.CharField(
        max_length=120, required=False, allow_blank=True, trim_whitespace=True
    )
    secondary_code = serializers.CharField(
        max_length=120, required=False, allow_blank=True, trim_whitespace=True
    )
    supplier_code = serializers.CharField(
        max_length=120, required=False, allow_blank=True, trim_whitespace=True
    )
    identifier_kind = serializers.ChoiceField(
        choices=[kind for kind, _label in IdentifierKind.CHOICES],
        required=False,
    )
    # Neither may go below zero: a negative cost on one handset paid for an
    # inflated one beside it while the line total still balanced.
    unit_cost = serializers.DecimalField(
        max_digits=18,
        decimal_places=6,
        required=False,
        allow_null=True,
        min_value=Decimal("0"),
    )
    list_price = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        required=False,
        allow_null=True,
        min_value=Decimal("0"),
    )
    attributes = serializers.DictField(required=False)
    #: The article's own warranty end date, when it arrives carrying one that
    #: is not ours to compute — a car under its maker's warranty (§17.3).
    warranty_override_expires_on = serializers.DateField(
        required=False, allow_null=True
    )
    notes = serializers.CharField(required=False, allow_blank=True)
    batch_code = serializers.CharField(
        max_length=120, required=False, allow_blank=True, trim_whitespace=True
    )

    def validate(self, attrs):
        """Warn about an identifier that looks wrong; never wall it off.

        A failed IMEI Luhn is almost always a keying error, and catching it at
        receipt beats catching it at a warranty claim two years later — but a
        guard that blocks a legitimate oddity gets disabled, and a disabled guard
        catches nothing. So the warnings ride back on the row and the client
        decides, exactly as ``purchase-cost-guard`` does for a mistyped cost.
        """
        code = attrs.get("code")
        if code:
            attrs["identifier_warnings"] = [
                warning.__dict__
                for warning in check_identifier(
                    code, kind=attrs.get("identifier_kind") or IdentifierKind.SERIAL
                )
            ]
        return attrs


class ReceiptBatchCaptureSerializer(serializers.Serializer):
    """One production lot on a delivery, with the quantity that arrived of it.

    Deliveries routinely bundle several lots under one order line, so a line may
    carry more than one of these and their quantities must sum to what was
    accepted.
    """

    code = serializers.CharField(
        max_length=120, required=False, allow_blank=True, trim_whitespace=True
    )
    quantity = _quantity_input_field(min_value=Decimal("0"), required=False)
    expiry_date = serializers.DateField(required=False, allow_null=True)
    manufactured_on = serializers.DateField(required=False, allow_null=True)
    gtin = serializers.CharField(
        max_length=14, required=False, allow_blank=True, trim_whitespace=True
    )
    barcode = serializers.CharField(
        max_length=120, required=False, allow_blank=True, trim_whitespace=True
    )
    unit_cost = serializers.DecimalField(
        max_digits=18,
        decimal_places=6,
        required=False,
        allow_null=True,
        min_value=Decimal("0"),
    )


class PurchaseLineSerializer(serializers.ModelSerializer):
    product = serializers.IntegerField(source="variant.product_id", read_only=True)
    variant = _PurchaseLineVariantField(
        # Validation reads variant.product for every line (expiry rule, unit
        # resolution); one JOIN here beats one product query per line.
        queryset=ProductVariant.objects.select_related("product"),
    )
    product_name = serializers.CharField(source="variant.product.name", read_only=True)
    variant_sku = serializers.CharField(source="variant.sku", read_only=True)
    variant_name = serializers.CharField(source="variant.display_name", read_only=True)
    # What a shelf sticker printed on receipt carries: the product's own scan
    # code and its selling price (a handset's own price, set at intake, wins
    # on its label).
    variant_barcode = serializers.CharField(source="variant.barcode", read_only=True)
    selling_price = serializers.DecimalField(
        source="variant.unit_price",
        max_digits=12,
        decimal_places=2,
        read_only=True,
    )
    # The key keeps its name because the client's question has not changed —
    # "must this line carry an expiry date?" — but the answer now comes from
    # ``expiry_required`` rather than from a flag that, since §18.4, means
    # "this has lots".
    tracks_expiry = serializers.BooleanField(
        source="variant.product.expiry_required",
        read_only=True,
    )
    # How closely this line's goods are identified, so the receiving sheet knows
    # whether to ask for serials, lots, both, or neither. Read off the product
    # the line already carries — a receiver must not have to know.
    tracking_mode = serializers.CharField(
        source="variant.product.tracking_mode",
        read_only=True,
    )
    # What sort of number the line's articles answer to — ``imei``, ``vin``,
    # ``serial`` … — so the scan loop can check an IMEI's Luhn digit while the
    # box is still open, instead of the warranty claim finding the typo. Blank
    # for goods that are not identified one by one.
    identifier_kind = serializers.SerializerMethodField()
    # What kind of article the line's goods are, so the capture sheet can draw
    # that kind's condition checklist beside each scanned identifier (§6.2).
    asset_type = serializers.IntegerField(
        source="variant.product.asset_type_id",
        read_only=True,
        default=None,
    )
    # Identifiers captured at the counter, for the one flow where ordering and
    # receiving are the same act: a shop buying a handset off a walk-in seller
    # scans the IMEI while the person is still standing there. Write-only and
    # stripped before the line is written — the units belong to the receipt the
    # POS cash purchase immediately makes, not to the order line.
    units = ReceiptUnitCaptureSerializer(many=True, required=False, write_only=True)
    # The lots the goods came in, captured at the same counter for the same
    # reason: a ``batch`` or ``serial_batch`` article bought over the counter is
    # received the moment it is bought. The receive endpoint's own shape, so a
    # row means the same thing on both paths — quantities in BASE units.
    batches = ReceiptBatchCaptureSerializer(many=True, required=False, write_only=True)
    line_total = serializers.DecimalField(max_digits=10, decimal_places=2, read_only=True)
    discount_amount = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    net_line_total = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    # Declared, not left to the model: the column's six places are for the
    # arithmetic, and a two-place cost must still read "12.50", not
    # "12.500000".
    unit_cost = UnitCostField(min_value=Decimal("0.00"))
    unit_cost_in_currency = UnitCostField(
        min_value=Decimal("0.00"),
        required=False,
        allow_null=True,
    )
    net_unit_cost = UnitCostField(read_only=True)
    effective_line_total = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    previous_unit_cost = serializers.SerializerMethodField()
    unit_cost_change = serializers.SerializerMethodField()
    unit_cost_change_percent = serializers.SerializerMethodField()
    unit_cost_changed = serializers.SerializerMethodField()
    allocated_landed_cost = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    landed_unit_cost = UnitCostField(read_only=True)
    effective_unit_cost = UnitCostField(read_only=True)
    # Quantities are decimals: fractional units (half an egg tray, 2.5 kg)
    # purchase and receive in fractions; whole-number units are enforced by
    # validate() against the unit's allows_fractional flag.
    adjusted_quantity = _quantity_read_field()
    accepted_quantity = _quantity_read_field()
    damaged_quantity = _quantity_read_field()
    cancelled_quantity = _quantity_read_field()
    received_quantity = _quantity_read_field()
    adjustable_quantity = _quantity_read_field()
    outstanding_quantity = _quantity_read_field()
    backordered_quantity = _quantity_read_field()
    over_received_quantity = _quantity_read_field()
    # The purchase unit is sent as a code; its base-conversion factor and the
    # base-unit equivalents are resolved/derived server-side and read-only.
    unit = serializers.CharField(
        required=False,
        allow_blank=True,
        max_length=32,
        trim_whitespace=True,
        default="",
    )
    unit_factor = serializers.DecimalField(
        max_digits=18,
        decimal_places=6,
        read_only=True,
    )
    unit_label = serializers.SerializerMethodField()
    base_quantity = serializers.SerializerMethodField()
    base_unit_cost = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )

    class Meta:
        model = PurchaseLine
        list_serializer_class = PurchaseLineListSerializer
        fields = [
            "id",
            "product",
            "variant",
            "product_name",
            "variant_sku",
            "variant_name",
            "variant_barcode",
            "selling_price",
            "tracks_expiry",
            "tracking_mode",
            "identifier_kind",
            "asset_type",
            "quantity",
            "unit",
            "unit_factor",
            "unit_label",
            "base_quantity",
            "base_unit_cost",
            "expiry_date",
            "adjusted_quantity",
            "accepted_quantity",
            "damaged_quantity",
            "cancelled_quantity",
            "received_quantity",
            "adjustable_quantity",
            "outstanding_quantity",
            "backordered_quantity",
            "over_received_quantity",
            "unit_cost",
            "discount_amount",
            "net_unit_cost",
            "previous_unit_cost",
            "unit_cost_change",
            "unit_cost_change_percent",
            "unit_cost_changed",
            # What the supplier's invoice says, in the ORDER's currency. Sending
            # it DERIVES "unit_cost" at the order's frozen rate, so a client
            # never sends two numbers that could disagree.
            "unit_cost_in_currency",
            "allocated_landed_cost",
            "landed_unit_cost",
            "effective_unit_cost",
            "effective_line_total",
            "net_line_total",
            "line_total",
            "units",
            "batches",
            "planned_units",
            "planned_batches",
        ]
        read_only_fields = (
            "id",
            "product_name",
            "variant_sku",
            "tracks_expiry",
            "tracking_mode",
            "asset_type",
            "unit_factor",
            "unit_label",
            "base_quantity",
            "base_unit_cost",
            "previous_unit_cost",
            "unit_cost_change",
            "unit_cost_change_percent",
            "unit_cost_changed",
            "discount_amount",
            "net_unit_cost",
            "allocated_landed_cost",
            "landed_unit_cost",
            "effective_unit_cost",
            "effective_line_total",
            "net_line_total",
            "adjusted_quantity",
            "accepted_quantity",
            "damaged_quantity",
            "cancelled_quantity",
            "received_quantity",
            "adjustable_quantity",
            "outstanding_quantity",
            "backordered_quantity",
            "over_received_quantity",
            "line_total",
            "planned_units",
            "planned_batches",
        )

    def get_identifier_kind(self, line):
        if not tracking.tracks_units(tracking.mode_of(line.variant)):
            return ""
        return tracking.identifier_kind_for(line.variant)

    def get_previous_unit_cost(self, line):
        previous_cost = self._previous_unit_cost(line)
        return None if previous_cost is None else money_string(previous_cost)

    # The comparison is made in money, as the previous cost is: a cost kept to
    # six places (3.866667) against a previous one shown to two (3.87) is the
    # same price, not a change of -0.003333.
    @staticmethod
    def _unit_cost_in_money(line):
        return line.unit_cost.quantize(Decimal("0.01"), rounding=ROUND_HALF_UP)

    def get_unit_cost_change(self, line):
        previous_cost = self._previous_unit_cost(line)
        if previous_cost is None:
            return None
        return money_string(self._unit_cost_in_money(line) - previous_cost)

    def get_unit_cost_change_percent(self, line):
        previous_cost = self._previous_unit_cost(line)
        if previous_cost in (None, Decimal("0.00")):
            return None
        percent = (
            (self._unit_cost_in_money(line) - previous_cost)
            / previous_cost
            * Decimal("100")
        )
        return money_string(percent)

    def get_unit_cost_changed(self, line):
        previous_cost = self._previous_unit_cost(line)
        if previous_cost is None:
            return False
        return self._unit_cost_in_money(line) != previous_cost

    _MISSING = object()

    @staticmethod
    def _base_unit_cost(unit_cost, unit_factor):
        # A cost PER BASE UNIT, full precision (no money quantize) so re-scaling
        # to this line's pack doesn't accumulate rounding into a phantom "cost
        # changed" flag. The single arithmetic implementation every path runs,
        # which is why the SQL annotation carries raw columns and not a quotient.
        factor = unit_factor or Decimal("1")
        if factor <= 0:
            return unit_cost
        return unit_cost / factor

    @classmethod
    def _base_unit_cost_of(cls, previous_line):
        if previous_line is None:
            return None
        return cls._base_unit_cost(previous_line.unit_cost, previous_line.unit_factor)

    @classmethod
    def _annotated_base_unit_cost(cls, line):
        """The previous cost already carried on the row by
        ``previous_purchase_line_annotations``, or ``_MISSING`` when this line
        did not come from an annotated queryset. ``None`` means the row was
        annotated and there is no earlier purchase."""
        unit_cost = getattr(line, "previous_line_unit_cost", cls._MISSING)
        if unit_cost is cls._MISSING or unit_cost is None:
            return unit_cost if unit_cost is cls._MISSING else None
        return cls._base_unit_cost(
            unit_cost,
            getattr(line, "previous_line_unit_factor", None),
        )

    @property
    def _previous_cost_cache(self):
        if not hasattr(self, "_previous_unit_cost_cache"):
            self._previous_unit_cost_cache = {}
        return self._previous_unit_cost_cache

    def prime_previous_unit_costs(self, lines):
        """Fill the previous-cost cache for many lines in 2 queries.

        Four serializer fields (previous_unit_cost, unit_cost_change,
        _change_percent, _changed) all read this one value, and the cache below
        already collapses them to one lookup per line — this collapses the
        remaining per-line lookups into one batched pass. Same arithmetic as the
        cold path, so a primed line and a cold one always agree.
        """
        cache = self._previous_cost_cache
        pending = []
        for line in lines:
            if line.pk in cache:
                continue
            annotated = self._annotated_base_unit_cost(line)
            if annotated is not self._MISSING:
                # The queryset that read this row already answered: no query.
                cache[line.pk] = annotated
            else:
                pending.append(line)
        # A lone pending line is cheaper cold (one lookup) than primed (two), so
        # leave it for ``_previous_base_unit_cost`` to resolve on its own.
        if len(pending) < 2:
            return
        for line_pk, previous_line in previous_purchase_lines_for(pending).items():
            cache[line_pk] = self._base_unit_cost_of(previous_line)

    def _previous_base_unit_cost(self, line):
        # Three ways this is answered, cheapest first: annotated onto the row by
        # the queryset that read it (free), primed in bulk by
        # ``PurchaseLineListSerializer`` (2 queries an order), or — for a lone
        # bare line — its own lookup.
        cache = self._previous_cost_cache
        if line.pk not in cache:
            annotated = self._annotated_base_unit_cost(line)
            cache[line.pk] = (
                annotated
                if annotated is not self._MISSING
                else self._base_unit_cost_of(
                    latest_purchase_line_for_variant(line.variant_id, before_line=line)
                )
            )
        return cache[line.pk]

    def _previous_unit_cost(self, line):
        # The previous purchase's cost re-expressed in THIS line's unit: the
        # last buy may have been a carton and this one loose pieces (or vice
        # versa), and comparing raw snapshots across packs turns a normal
        # restock into a fake ±3000% cost swing.
        previous_base = self._previous_base_unit_cost(line)
        if previous_base is None:
            return None
        factor = line.unit_factor or Decimal("1")
        if factor <= 0:
            factor = Decimal("1")
        return (previous_base * factor).quantize(Decimal("0.01"))

    def get_base_quantity(self, line):
        return str(line.to_base_quantity(line.quantity))

    def get_unit_label(self, line):
        return unit_label_for(line.unit or line.variant.product.unit, self.context)

    def validate_quantity(self, value):
        if value <= 0:
            raise serializers.ValidationError("Quantity must be positive.")
        return value

    def validate_unit_cost(self, value):
        if value < Decimal("0.00"):
            raise serializers.ValidationError("Unit cost cannot be negative.")
        return value

    def validate(self, attrs):
        variant = attrs.get("variant", getattr(self.instance, "variant", None))
        if variant is None:
            raise serializers.ValidationError({"variant": "Variant is required."})
        # No expiry date is asked of an order line. Dates belong to lots, and a
        # lot is only known when the boxes arrive: a delivery of two lots has
        # two dates, which no single date typed at ordering can be. Receiving
        # demands one per lot where the product's ``expiry_required`` says so
        # (see ``receipt_line_expiry``); the line's own date stays optional.
        attrs["variant"] = variant
        # Resolve the purchase unit + snapshot its base-conversion factor. The
        # factor only converts to base units when stock is touched at
        # submit/receive time. Quantities may be fractional for any unit (the
        # buyer's choice) — same rule sales lines follow.
        requested_unit = attrs.get("unit")
        if requested_unit is None:
            requested_unit = getattr(self.instance, "unit", "") or ""
        quantity = attrs.get("quantity", getattr(self.instance, "quantity", None))
        # The base unit-of-measure row is looked up per line otherwise; the
        # order's lines share one code→row map through the serializer context.
        prime_base_unit_from_cache(
            variant.product, self.context.setdefault("_base_uoms", {})
        )
        try:
            resolved = resolve_unit(
                variant.product, requested_unit, field="unit", for_purchase=True
            )
            if quantity is not None:
                validate_unit_quantity(Decimal(quantity), resolved)
        except UnitConversionError as error:
            raise serializers.ValidationError({error.field: error.message})
        attrs["unit"] = resolved.code
        attrs["unit_factor"] = resolved.factor
        # The counter purchase receives in the same call, so its lots and
        # serials go straight to that receipt (``create_pos_cash_purchase``).
        # On every other order they are what the buyer already knows while
        # typing it — stored on the line, and what its receipt starts from.
        if not self.context.get("pos_cash_purchase") and (
            "units" in attrs or "batches" in attrs
        ):
            base_quantity = Decimal(
                quantity if quantity is not None else 0
            ) * Decimal(resolved.factor)
            (
                attrs["planned_units"],
                attrs["planned_batches"],
            ) = planned_capture_from_line_attrs(
                variant=variant,
                base_quantity=base_quantity,
                units=attrs.pop("units", None),
                batches=attrs.pop("batches", None),
            )
        return attrs


class PurchaseOrderLandedCostEntrySerializer(serializers.ModelSerializer):
    class Meta:
        model = PurchaseOrderLandedCostEntry
        fields = ["id", "name", "amount"]
        read_only_fields = ("id",)

    def validate_name(self, value):
        name = value.strip()
        if not name:
            raise serializers.ValidationError("Name is required.")
        return name

    def validate_amount(self, value):
        if value < Decimal("0.00"):
            raise serializers.ValidationError("Amount cannot be negative.")
        return value


def raise_cost_warnings(anomalies, *, blocking=False):
    """Turn suspicious costs into one structured 400.

    Shaped like ``raise_identity_conflicts``: a flat ``cost_warnings`` list the
    app parses to mark the exact rows, plus per-line ``lines`` entries so any
    plain DRF client still renders something useful. Each warning carries
    ``blocking``, telling the client whether confirming is even on offer — a
    cashier on the POS path has no override, and an app that offered one would
    be lying about what happens next. It rides inside the warning rather than at
    the top level because DRF wraps a bare scalar leaf in a list on its way out.
    """
    if not anomalies:
        return

    detail = {
        "cost_warnings": [
            anomaly.as_payload(blocking=blocking) for anomaly in anomalies
        ],
    }
    rows: dict[int, dict] = {}
    for anomaly in anomalies:
        rows.setdefault(anomaly.index, {}).setdefault("unit_cost", []).append(
            anomaly.message
        )
    if rows:
        detail["lines"] = [rows.get(index, {}) for index in range(max(rows) + 1)]
    raise serializers.ValidationError(detail)


def money_string(value):
    return str(value.quantize(Decimal("0.01")))


class PurchaseReceiptLineSerializer(serializers.ModelSerializer):
    product = serializers.IntegerField(source="variant.product_id", read_only=True)
    product_name = serializers.CharField(source="variant.product.name", read_only=True)
    variant_sku = serializers.CharField(source="variant.sku", read_only=True)
    variant_name = serializers.CharField(source="variant.display_name", read_only=True)
    # The key keeps its name because the client's question has not changed —
    # "must this line carry an expiry date?" — but the answer now comes from
    # ``expiry_required`` rather than from a flag that, since §18.4, means
    # "this has lots".
    tracks_expiry = serializers.BooleanField(
        source="variant.product.expiry_required",
        read_only=True,
    )
    received_quantity = _quantity_read_field()
    backordered_quantity = _quantity_read_field()

    class Meta:
        model = PurchaseReceiptLine
        fields = [
            "id",
            "purchase_line",
            "product",
            "variant",
            "product_name",
            "variant_sku",
            "variant_name",
            "tracks_expiry",
            "ordered_quantity",
            "outstanding_before",
            "accepted_quantity",
            "damaged_quantity",
            "cancelled_quantity",
            "received_quantity",
            "expected_reduction_quantity",
            "over_received_quantity",
            "outstanding_after",
            "backordered_quantity",
            "expiry_date",
            "notes",
            "created_at",
        ]
        read_only_fields = fields


class PurchaseReceiptSerializer(serializers.ModelSerializer):
    lines = PurchaseReceiptLineSerializer(many=True, read_only=True)
    created_by_username = serializers.CharField(
        source="created_by.username",
        read_only=True,
    )

    class Meta:
        model = PurchaseReceipt
        fields = [
            "id",
            "purchase_order",
            "notes",
            "received_at",
            "created_by",
            "created_by_username",
            "lines",
            "created_at",
            "updated_at",
        ]
        read_only_fields = fields


class PurchaseOrderAdjustmentLineSerializer(serializers.ModelSerializer):
    product = serializers.IntegerField(source="variant.product_id", read_only=True)
    product_name = serializers.CharField(source="variant.product.name", read_only=True)
    variant_sku = serializers.CharField(source="variant.sku", read_only=True)
    variant_name = serializers.CharField(source="variant.display_name", read_only=True)
    line_total = serializers.DecimalField(max_digits=10, decimal_places=2, read_only=True)

    class Meta:
        model = PurchaseOrderAdjustmentLine
        fields = [
            "id",
            "purchase_line",
            "product",
            "variant",
            "product_name",
            "variant_sku",
            "variant_name",
            "quantity",
            "unit_cost",
            "line_total",
        ]
        read_only_fields = fields


class ProductCostHistorySerializer(serializers.ModelSerializer):
    product = serializers.IntegerField(
        source="variant.product_id",
        read_only=True,
    )
    # Pack context: unit_cost/effective_unit_cost are per the line's own
    # purchase unit, so a carton row (162) sits next to piece rows (0.45).
    # Clients label the pack and/or fall back to the per-base figures.
    unit_label = serializers.SerializerMethodField()
    unit_factor = serializers.DecimalField(
        max_digits=18,
        decimal_places=6,
        read_only=True,
    )
    unit_cost = UnitCostField(read_only=True)
    effective_unit_cost = UnitCostField(read_only=True)
    landed_unit_cost = UnitCostField(read_only=True)
    base_unit_cost = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    effective_base_unit_cost = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    variant = serializers.IntegerField(
        source="variant_id",
        read_only=True,
    )
    variant_name = serializers.CharField(source="variant.display_name", read_only=True)
    purchase_order = serializers.IntegerField(
        source="purchase_order_id",
        read_only=True,
    )
    order_number = serializers.CharField(
        source="purchase_order.order_number",
        read_only=True,
    )
    supplier = serializers.IntegerField(
        source="purchase_order.supplier_id",
        read_only=True,
    )
    supplier_name = serializers.CharField(
        source="purchase_order.supplier.name",
        read_only=True,
    )
    received_at = serializers.DateTimeField(
        source="purchase_order.received_at",
        read_only=True,
    )
    submitted_at = serializers.DateTimeField(
        source="purchase_order.submitted_at",
        read_only=True,
    )
    # Which kind of event set this cost. Cost history merges purchase lines
    # with opening balances (see ``ProductOpeningCostSerializer``), and a row
    # with no supplier is a different thing from a purchase whose supplier was
    # left blank — the client labels the two differently.
    source = serializers.SerializerMethodField()

    def get_source(self, line):
        return "purchase"

    class Meta:
        model = PurchaseLine
        fields = [
            "id",
            "source",
            "product",
            "variant",
            "variant_name",
            "purchase_order",
            "order_number",
            "supplier",
            "supplier_name",
            "quantity",
            "unit",
            "unit_label",
            "unit_factor",
            "unit_cost",
            "effective_unit_cost",
            "base_unit_cost",
            "effective_base_unit_cost",
            "landed_unit_cost",
            "expiry_date",
            "received_at",
            "submitted_at",
            "created_at",
        ]
        read_only_fields = fields

    def get_unit_label(self, line):
        return unit_label_for(line.unit or line.variant.product.unit, self.context)


def _rate_field():
    """One opening balance's cost per base unit, as money."""
    return serializers.DecimalField(
        source="valuation_rate",
        max_digits=18,
        decimal_places=2,
        read_only=True,
    )


class ProductOpeningCostSerializer(serializers.Serializer):
    """An opening balance rendered in the cost-history row shape.

    Same keys as ``ProductCostHistorySerializer`` so the two can be merged into
    one list and one client model reads both. The purchase-only keys are
    present and null rather than absent: an opening balance has no supplier and
    no order, and saying so is what lets the client label it as what it is
    instead of as a purchase with fields missing.

    Every figure is already per BASE unit — the ledger has no other
    denomination — so ``unit_factor`` is 1 and the per-pack and per-base costs
    are the same number.
    """

    id = serializers.IntegerField(read_only=True)
    source = serializers.SerializerMethodField()
    product = serializers.IntegerField(source="variant.product_id", read_only=True)
    variant = serializers.IntegerField(source="variant_id", read_only=True)
    variant_name = serializers.CharField(source="variant.display_name", read_only=True)
    purchase_order = serializers.SerializerMethodField()
    order_number = serializers.SerializerMethodField()
    supplier = serializers.SerializerMethodField()
    supplier_name = serializers.SerializerMethodField()
    quantity = serializers.DecimalField(
        source="quantity_change",
        max_digits=14,
        decimal_places=3,
        read_only=True,
    )
    unit = serializers.SerializerMethodField()
    unit_label = serializers.SerializerMethodField()
    unit_factor = serializers.SerializerMethodField()
    # Declared as DecimalFields over the ledger's own rate rather than as
    # method fields, so they render exactly as the purchase row's do — a
    # quantized string. A method field would hand DRF a raw Decimal, which the
    # JSON renderer turns into a float, and one list would then carry money in
    # two shapes.
    unit_cost = _rate_field()
    effective_unit_cost = _rate_field()
    base_unit_cost = _rate_field()
    effective_base_unit_cost = _rate_field()
    landed_unit_cost = serializers.SerializerMethodField()
    expiry_date = serializers.SerializerMethodField()
    received_at = serializers.DateTimeField(source="posting_at", read_only=True)
    submitted_at = serializers.DateTimeField(source="posting_at", read_only=True)
    created_at = serializers.DateTimeField(source="posting_at", read_only=True)

    def get_source(self, entry):
        return "opening"

    def get_purchase_order(self, entry):
        return None

    def get_order_number(self, entry):
        return None

    def get_supplier(self, entry):
        return None

    def get_supplier_name(self, entry):
        return None

    def get_unit(self, entry):
        return entry.variant.product.unit

    def get_unit_label(self, entry):
        return unit_label_for(entry.variant.product.unit, self.context)

    def get_unit_factor(self, entry):
        # Already a string, for the same reason the rates above are: the
        # purchase row's unit_factor is a DecimalField and renders as one.
        return "1.000000"

    def get_landed_unit_cost(self, entry):
        return None

    def get_expiry_date(self, entry):
        return None


class PurchaseAdjustmentHistorySerializer(serializers.ModelSerializer):
    adjustment = serializers.IntegerField(source="adjustment_id", read_only=True)
    adjustment_type = serializers.CharField(
        source="adjustment.adjustment_type",
        read_only=True,
    )
    settlement_method = serializers.CharField(
        source="adjustment.settlement_method",
        read_only=True,
    )
    reason = serializers.CharField(source="adjustment.reason", read_only=True)
    adjustment_amount = serializers.DecimalField(
        source="adjustment.amount",
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    outbound_amount = serializers.DecimalField(
        source="adjustment.outbound_amount",
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    replacement_amount = serializers.DecimalField(
        source="adjustment.replacement_amount",
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    net_amount = serializers.DecimalField(
        source="adjustment.net_amount",
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    purchase_order = serializers.IntegerField(
        source="adjustment.purchase_order_id",
        read_only=True,
    )
    order_number = serializers.CharField(
        source="adjustment.purchase_order.order_number",
        read_only=True,
    )
    supplier = serializers.IntegerField(
        source="adjustment.purchase_order.supplier_id",
        read_only=True,
    )
    supplier_name = serializers.CharField(
        source="adjustment.purchase_order.supplier.name",
        read_only=True,
    )
    product = serializers.IntegerField(source="variant.product_id", read_only=True)
    product_name = serializers.CharField(source="variant.product.name", read_only=True)
    variant_sku = serializers.CharField(source="variant.sku", read_only=True)
    variant_name = serializers.CharField(source="variant.display_name", read_only=True)
    line_total = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    created_at = serializers.DateTimeField(
        source="adjustment.created_at",
        read_only=True,
    )

    class Meta:
        model = PurchaseOrderAdjustmentLine
        fields = [
            "id",
            "adjustment",
            "adjustment_type",
            "settlement_method",
            "reason",
            "adjustment_amount",
            "outbound_amount",
            "replacement_amount",
            "net_amount",
            "purchase_order",
            "order_number",
            "supplier",
            "supplier_name",
            "purchase_line",
            "product",
            "product_name",
            "variant_sku",
            "variant",
            "variant_name",
            "quantity",
            "unit_cost",
            "line_total",
            "created_at",
        ]
        read_only_fields = fields


class PurchaseOrderAdjustmentReplacementLineSerializer(serializers.ModelSerializer):
    product = serializers.IntegerField(source="variant.product_id", read_only=True)
    product_name = serializers.CharField(source="variant.product.name", read_only=True)
    variant_sku = serializers.CharField(source="variant.sku", read_only=True)
    variant_name = serializers.CharField(source="variant.display_name", read_only=True)
    line_total = serializers.DecimalField(max_digits=10, decimal_places=2, read_only=True)

    class Meta:
        model = PurchaseOrderAdjustmentReplacementLine
        fields = [
            "id",
            "product",
            "variant",
            "product_name",
            "variant_sku",
            "variant_name",
            "quantity",
            "unit_cost",
            "line_total",
        ]
        read_only_fields = fields


class SupplierCreditSerializer(serializers.ModelSerializer):
    class Meta:
        model = SupplierCredit
        fields = [
            "id",
            "supplier",
            "purchase_order",
            "adjustment",
            "amount",
            "remaining_amount",
            "status",
            "reason",
            "created_at",
        ]
        read_only_fields = fields


class PurchaseOrderAdjustmentSerializer(serializers.ModelSerializer):
    lines = PurchaseOrderAdjustmentLineSerializer(many=True, read_only=True)
    replacement_lines = PurchaseOrderAdjustmentReplacementLineSerializer(
        many=True,
        read_only=True,
    )
    created_by_username = serializers.CharField(
        source="created_by.username",
        read_only=True,
    )
    supplier_credit = SupplierCreditSerializer(read_only=True)
    credits = serializers.SerializerMethodField()

    class Meta:
        model = PurchaseOrderAdjustment
        fields = [
            "id",
            "adjustment_type",
            "amount",
            "outbound_amount",
            "replacement_amount",
            "net_amount",
            "settlement_method",
            "reason",
            "created_by",
            "created_by_username",
            "lines",
            "replacement_lines",
            "supplier_credit",
            "credits",
            "created_at",
            "updated_at",
        ]
        read_only_fields = fields

    def get_credits(self, adjustment):
        credit = getattr(adjustment, "supplier_credit", None)
        if credit is None:
            return []
        return [SupplierCreditSerializer(credit).data]


class PurchaseDiscountPreviewLineSerializer(serializers.Serializer):
    # Resolved from the map the parent primes (one query for the whole
    # preview); the field's own per-line lookup was the preview's only cost
    # that grew with the order (21 of 28 queries on a 20-line preview) — and
    # the editor re-previews on every edit.
    variant = _PurchaseLineVariantField(
        queryset=ProductVariant.objects.select_related("product"),
    )
    quantity = _quantity_input_field(min_value=Decimal('0.001'))
    unit_cost = UnitCostField(min_value=Decimal("0.00"))
    # The purchase unit the buyer is typing in — blank for the product's base
    # unit. The editor has always sent it; the preview used to drop it on the
    # floor, which left every figure that crosses into base units unable to
    # tell a carton from a piece. Resolved to a factor by the PARENT
    # serializer, after the variants are bulk-loaded, so previewing a wide
    # order does not cost a product query per line.
    unit = serializers.CharField(
        required=False,
        allow_blank=True,
        default="",
        trim_whitespace=True,
    )

    def validate(self, attrs):
        variant = attrs.get("variant")
        if variant is None:
            raise serializers.ValidationError({"variant": "Variant is required."})
        attrs["variant"] = variant
        return attrs


class PurchaseDiscountPreviewSerializer(serializers.Serializer):
    supplier = serializers.PrimaryKeyRelatedField(queryset=Supplier.objects.all())
    lines = PurchaseDiscountPreviewLineSerializer(many=True, allow_empty=False)
    discount_code = serializers.CharField(
        required=False,
        allow_blank=True,
        trim_whitespace=True,
        write_only=True,
    )
    discount_codes = serializers.ListField(
        child=serializers.CharField(allow_blank=False, trim_whitespace=True),
        required=False,
        allow_empty=True,
        write_only=True,
    )
    landed_cost_entries = PurchaseOrderLandedCostEntrySerializer(
        many=True,
        required=False,
        allow_empty=True,
    )
    landed_cost_allocation_method = serializers.ChoiceField(
        choices=PurchaseOrder.LandedCostAllocationMethod.choices,
        required=False,
        default=PurchaseOrder.LandedCostAllocationMethod.LINE_VALUE,
    )
    extra_discount_amount = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        required=False,
        default=Decimal("0.00"),
        min_value=Decimal("0.00"),
    )

    def to_internal_value(self, data):
        if isinstance(data, dict):
            reject_legacy_landed_cost_fields(data)
            prime_line_variants_into_context(self.context, data.get("lines"))
        return super().to_internal_value(data)

    def validate(self, attrs):
        coupon_codes = normalized_purchase_discount_codes(attrs)
        # The PO editor re-previews on every line edit, so the per-line reads
        # below (product, its categories, and the variant display name in
        # purchase_preview_line_payloads) are bulk-loaded once up front instead
        # of costing 3 queries per line.
        preload_line_variants(attrs["lines"])
        resolve_preview_line_units(attrs["lines"])
        discount_lines = tuple(
            DiscountLineInput(
                key=str(index),
                product_id=line["variant"].product_id,
                variant_id=line["variant"].pk,
                quantity=line["quantity"],
                unit_amount=line["unit_cost"],
                # .all() (not .values_list) so the preloaded product__categories
                # prefetch is reused instead of firing a query per line.
                category_ids=tuple(
                    category.id for category in line["variant"].product.categories.all()
                ),
            )
            for index, line in enumerate(attrs["lines"])
        )
        context = DiscountContext(
            channel=DiscountRule.Channel.PURCHASING,
            supplier_id=attrs["supplier"].pk,
            coupon_codes=coupon_codes,
            lines=discount_lines,
        )
        # Preview only — route through the Redis guard the POS already uses
        # (apps.discounts.cache), never the raw engine:
        #   * no active PURCHASING/BOTH rule -> skip the engine and its rule scan
        #     entirely (1 Redis read instead of 1 query + a full engine pass), the
        #     common case for a shop that runs no purchasing promotions;
        #   * otherwise memoise per exact cart, so the preview refreshes that
        #     cannot change the discount — editing landed-cost entries, the
        #     allocation method or the manual extra discount, none of which are in
        #     the digest — are served from Redis instead of re-running the engine's
        #     7 queries (rule scan + 5 M2M prefetches + tiers).
        # Fail-open: any Redis hiccup falls straight through to a live compute.
        # PurchaseOrder.recalculate() stays on the raw engine, so nothing that
        # persists money reads through this cache.
        discount_result = preview_with_cache(
            context,
            lambda: DiscountEngine().calculate(context),
        )
        attrs["coupon_codes"] = coupon_codes
        attrs["discount_result"] = discount_result
        return attrs

    @property
    def preview_data(self):
        discount_result = self.validated_data["discount_result"]
        landed_cost_total = landed_cost_total_from_validated_data(
            self.validated_data
        )
        coupon_codes = self.validated_data.get("coupon_codes", ())
        # The one-off manual discount, clamped exactly like recalculate().
        extra_discount = min(
            self.validated_data.get("extra_discount_amount") or Decimal("0.00"),
            max(
                discount_result.subtotal - discount_result.discount_total,
                Decimal("0.00"),
            ),
        )
        discount_total = discount_result.discount_total + extra_discount
        return {
            "subtotal": f"{discount_result.subtotal:.2f}",
            "discount_total": f"{discount_total:.2f}",
            "extra_discount_amount": f"{extra_discount:.2f}",
            "landed_cost_total": f"{landed_cost_total:.2f}",
            "total": f"{(discount_result.total - extra_discount + landed_cost_total):.2f}",
            "lines": purchase_preview_line_payloads(
                lines=self.validated_data["lines"],
                discount_result=discount_result,
                landed_cost_total=landed_cost_total,
                landed_cost_allocation_method=self.validated_data[
                    "landed_cost_allocation_method"
                ],
                extra_discount=extra_discount,
            ),
            "applied_discounts": [
                {
                    "rule_id": application.rule_id,
                    "rule_name": application.rule_name,
                    "coupon_code": application.coupon_code,
                    "source": application.source,
                    "scope": application.scope,
                    "value_type": application.value_type,
                    "value": f"{application.value:.4f}",
                    "discount_amount": f"{application.amount:.2f}",
                    **application.metadata_dict(),
                    "allocations": application.allocation_dicts(),
                }
                for application in discount_result.applications
            ],
            "unapplied_discount_codes": unapplied_purchase_discount_codes(
                discount_result,
                coupon_codes,
            ),
        }


def normalized_purchase_discount_codes(attrs):
    discount_codes = list(attrs.get("discount_codes") or [])
    single_code = attrs.get("discount_code")
    if single_code:
        discount_codes.append(single_code)
    normalized_codes = []
    for code in discount_codes:
        normalized = normalize_coupon_code(code)
        if normalized and normalized not in normalized_codes:
            normalized_codes.append(normalized)
    return tuple(normalized_codes)


def reject_legacy_landed_cost_fields(data):
    legacy_fields = (
        "shipping_amount",
        "shipping_cost",
        "customs_amount",
        "customs_cost",
        "handling_amount",
        "handling_cost",
        "landed_costs",
    )
    errors = {
        field: "Use landed_cost_entries."
        for field in legacy_fields
        if field in data
    }
    if errors:
        raise serializers.ValidationError(errors)


def landed_cost_total_from_validated_data(data):
    return sum(
        (entry["amount"] for entry in data.get("landed_cost_entries", ())),
        Decimal("0.00"),
    ).quantize(Decimal("0.01"))


def unapplied_purchase_discount_codes(discount_result, discount_codes):
    requested_codes = {
        normalize_coupon_code(code)
        for code in discount_codes or ()
        if normalize_coupon_code(code)
    }
    applied_codes = {
        normalize_coupon_code(application.coupon_code)
        for application in discount_result.applications
        if application.source == DiscountRule.ApplicationType.COUPON_CODE
    }
    return sorted(requested_codes - applied_codes)


def resolve_preview_line_units(lines):
    """Snapshot each preview line's base-conversion factor.

    ``PurchaseLineSerializer`` does this for a line that is actually saved; the
    preview needs the same snapshot or it cannot answer any question that
    crosses into base units, and quotes a figure the saved order contradicts.
    Called from the parent serializer *after* ``preload_line_variants``, so
    ``variant.product`` is already in memory.
    """
    # Reported per line and aligned by index, the way the save endpoint reports
    # the same rejection, so the editor can reuse its line-error handling.
    line_errors = [{} for _ in lines]
    for index, line in enumerate(lines):
        code = (line.get("unit") or "").strip()
        if not code:
            # Base unit: the overwhelmingly common case, and the one the
            # editor sends nothing for. Short-circuited so a plain preview
            # never reads ``variant.product`` just to learn the base code.
            line["unit"] = ""
            line["unit_factor"] = Decimal("1")
            continue
        try:
            resolved = resolve_unit(
                line["variant"].product, code, field="unit", for_purchase=True
            )
        except UnitConversionError as error:
            line_errors[index] = {error.field: error.message}
            continue
        line["unit"] = resolved.code
        line["unit_factor"] = resolved.factor
    if any(line_errors):
        raise serializers.ValidationError({"lines": line_errors})


def preview_line_base_quantity(line):
    """A preview line's quantity in base units, rounded exactly as
    ``PurchaseLine.to_base_quantity`` rounds it — the preview and the writer
    have to agree digit for digit, not merely in intent."""
    factor = line.get("unit_factor") or Decimal("1")
    return (Decimal(line["quantity"]) * factor).quantize(Decimal("0.001"))


def purchase_preview_line_payloads(
    *,
    lines,
    discount_result,
    landed_cost_total,
    landed_cost_allocation_method,
    extra_discount=Decimal("0.00"),
):
    discounts_by_key = {str(index): Decimal("0.00") for index in range(len(lines))}
    for application in discount_result.applications:
        for allocation in application.allocations:
            discounts_by_key[allocation.line_key] = (
                discounts_by_key[allocation.line_key] + allocation.amount
            ).quantize(Decimal("0.01"))

    net_totals_by_key = {}
    quantities_by_key = {}
    for index, line in enumerate(lines):
        key = str(index)
        line_total = (line["unit_cost"] * Decimal(line["quantity"])).quantize(
            Decimal("0.01"), rounding=ROUND_HALF_UP
        )
        net_totals_by_key[key] = (line_total - discounts_by_key[key]).quantize(
            Decimal("0.01")
        )
        quantities_by_key[key] = Decimal(line["quantity"])

    # Line keys are stringified indices, but allocate_discount_amount breaks a
    # remainder tie on the key *as a string*, so "10" sorts ahead of "2" and the
    # leftover cents settle on different lines than PurchaseOrder's own
    # allocator, which ties on the integer pk. Pad to a fixed width so string
    # order is index order — for the landed costs as much as the manual
    # discount, since both are spread by the same allocator.
    padded = {str(index): f"{index:06d}" for index in range(len(lines))}

    # The manual order-level discount reaches the lines here exactly as it does
    # in PurchaseOrder.recalculate(), and before the landed-cost weights are
    # read — otherwise the preview quotes per-line costs the save then
    # contradicts.
    if extra_discount > Decimal("0.00"):
        extra_shares = {
            allocation.line_key: allocation.amount
            for allocation in allocate_discount_amount(
                extra_discount,
                {padded[key]: net for key, net in net_totals_by_key.items()},
            )
        }
        for key in net_totals_by_key:
            share = extra_shares.get(padded[key], Decimal("0.00"))
            if share <= Decimal("0.00"):
                continue
            discounts_by_key[key] = (discounts_by_key[key] + share).quantize(
                Decimal("0.01")
            )
            net_totals_by_key[key] = (net_totals_by_key[key] - share).quantize(
                Decimal("0.01")
            )

    if landed_cost_allocation_method == PurchaseOrder.LandedCostAllocationMethod.QUANTITY:
        weights = quantities_by_key
    elif (
        landed_cost_allocation_method
        == PurchaseOrder.LandedCostAllocationMethod.RETAIL_VALUE
    ):
        # ``unit_price`` is per BASE unit, so the quantity meeting it has to be
        # in base units too — mirroring PurchaseOrder._landed_cost_weights()
        # down to the 3dp intermediate, since a preview that rounds differently
        # from the writer is the same defect in a nicer disguise.
        weights = {
            str(index): (
                line["variant"].unit_price * preview_line_base_quantity(line)
            ).quantize(Decimal("0.01"))
            for index, line in enumerate(lines)
        }
    elif landed_cost_allocation_method == PurchaseOrder.LandedCostAllocationMethod.EQUAL:
        weights = {str(index): Decimal("1.00") for index in range(len(lines))}
    else:
        weights = net_totals_by_key
    # PurchaseOrder._landed_cost_allocations() falls back to quantity weights
    # whenever the chosen method weighs the whole order at zero, whichever
    # method that is. Applying the fallback to the cost method alone left a
    # retail-value order whose variants are every one priced 0.00 previewing no
    # landed cost at all, and then saving with the whole of it on the lines.
    if sum(weights.values(), Decimal("0.00")) == Decimal("0.00"):
        weights = quantities_by_key
    landed_by_padded = {
        allocation.line_key: allocation.amount
        for allocation in allocate_discount_amount(
            landed_cost_total,
            {padded[key]: weight for key, weight in weights.items()},
        )
    }
    landed_allocations = {
        key: landed_by_padded.get(pad, Decimal("0.00"))
        for key, pad in padded.items()
    }

    payloads = []
    for index, line in enumerate(lines):
        key = str(index)
        variant = line["variant"]
        product = variant.product
        quantity = Decimal(line["quantity"])
        line_total = (line["unit_cost"] * quantity).quantize(
            Decimal("0.01"), rounding=ROUND_HALF_UP
        )
        discount_amount = discounts_by_key[key]
        net_line_total = net_totals_by_key[key]
        allocated_landed_cost = landed_allocations.get(key, Decimal("0.00"))
        # The same figures, rounded the same way, as PurchaseOrder.recalculate()
        # writes: a preview that rounds differently from the save quotes costs
        # the save then contradicts. Per-unit costs are rates (six places).
        net_unit_cost = quantize_cost(net_line_total / quantity)
        landed_unit_cost = quantize_cost(allocated_landed_cost / quantity)
        effective_unit_cost = quantize_cost(net_unit_cost + landed_unit_cost)
        payloads.append(
            {
                "product": product.pk,
                "variant": variant.pk,
                "product_name": product.name,
                "variant_sku": variant.sku,
                "variant_name": variant.display_name,
                # Not int(): a half tray truncated to 0 never matched its draft
                # line, so the line lost its discount and landed-cost figures.
                "quantity": f"{quantity.quantize(Decimal('0.001')):f}",
                "unit_cost": cost_string(line["unit_cost"]),
                "line_total": f"{line_total:.2f}",
                "discount_amount": f"{discount_amount:.2f}",
                "net_line_total": f"{net_line_total:.2f}",
                "net_unit_cost": cost_string(net_unit_cost),
                "allocated_landed_cost": f"{allocated_landed_cost:.2f}",
                "landed_unit_cost": cost_string(landed_unit_cost),
                "effective_unit_cost": cost_string(effective_unit_cost),
                "effective_line_total": (
                    f"{(net_line_total + allocated_landed_cost):.2f}"
                ),
            }
        )
    return payloads


class PurchaseOrderAuditEventSerializer(serializers.ModelSerializer):
    created_by_username = serializers.CharField(
        source="created_by.username",
        read_only=True,
    )

    class Meta:
        model = PurchaseOrderAuditEvent
        fields = [
            "id",
            "purchase_order",
            "order_number",
            "action",
            "message",
            "details",
            "created_by",
            "created_by_username",
            "created_at",
        ]
        read_only_fields = fields


class PurchaseOrderListSerializer(serializers.ModelSerializer):
    """Lightweight serializer for the purchase-order list. Carries the summary
    fields, a line COUNT (the row shows the count, never the items), and the
    payment status, but omits the line items and the heavy
    receipt/adjustment/audit/attachment trees the detail screen re-fetches on
    open. Shipping the fully-serialized line items just to render a count was the
    bulk of the list payload."""

    warehouse_name = serializers.CharField(source="warehouse.name", read_only=True)
    line_count = serializers.IntegerField(read_only=True)
    supplier_name = serializers.CharField(source="supplier.name", read_only=True)
    supplier_reference = serializers.CharField(
        source="supplier_invoice_number",
        read_only=True,
    )
    balance_due = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    payment_status = serializers.CharField(read_only=True)
    is_overdue = serializers.BooleanField(read_only=True)
    # Answered here rather than re-derived from status on the client: an order
    # stays correctable until money settles against it, and one rule decides
    # that for the list, the details screen and the save itself.
    is_editable = serializers.SerializerMethodField()

    def get_is_editable(self, purchase_order):
        return purchase_order_is_editable(purchase_order)

    class Meta:
        model = PurchaseOrder
        fields = [
            "id",
            "order_number",
            "supplier",
            "warehouse",
            "warehouse_name",
            "supplier_name",
            "supplier_invoice_number",
            "supplier_invoice_date",
            "supplier_reference",
            "status",
            "is_editable",
            "due_date",
            "line_count",
            "subtotal",
            "discount_total",
            "extra_discount_amount",
            "total",
            "cancelled_total",
            "balance_due",
            "payment_status",
            "is_overdue",
            "submitted_at",
            "received_at",
            "created_at",
            "updated_at",
        ]
        read_only_fields = fields


class _CurrencyCarrier:
    """Adapts serializer attrs to what ``apps.purchasing.currency`` reads.

    The service takes "something with ``currency_id`` and ``exchange_rate``" so
    it works identically on a saved order and on the attrs of one being
    validated — the conversion has one implementation, not two.
    """

    def __init__(self, currency_id, exchange_rate):
        self.currency_id = currency_id
        self.exchange_rate = exchange_rate


class PurchaseOrderSerializer(DocumentLifecycleFields, serializers.ModelSerializer):
    warehouse_name = serializers.CharField(source="warehouse.name", read_only=True)
    lines = PurchaseLineSerializer(many=True, allow_empty=False)
    # What the supplier invoiced, summed. Derived rather than stored: it exists
    # so a buyer can check the screen against the paper invoice, and it never
    # feeds an aggregate — the stored totals stay base currency, which is what
    # every report reads.
    foreign_total = serializers.SerializerMethodField()
    # Set by the purchasing screen after the buyer has seen the cost warnings
    # and confirmed them. Never honoured on the POS cash-purchase path, which
    # blocks outright — see apps.purchasing.cost_guard.
    acknowledge_cost_warnings = serializers.BooleanField(
        required=False,
        default=False,
        write_only=True,
    )
    # The handsets a corrected received order no longer says arrived — the
    # owner's choice, asked for when a serial line is lowered and more of its
    # articles are still on the shelf than leave (``identified_order_edit``).
    removed_units = serializers.ListField(
        child=serializers.IntegerField(min_value=1),
        required=False,
        write_only=True,
        allow_empty=True,
    )
    receipts = PurchaseReceiptSerializer(many=True, read_only=True)
    adjustments = PurchaseOrderAdjustmentSerializer(many=True, read_only=True)
    audit_events = PurchaseOrderAuditEventSerializer(many=True, read_only=True)
    landed_cost_entries = PurchaseOrderLandedCostEntrySerializer(
        many=True,
        required=False,
        allow_empty=True,
    )
    supplier_name = serializers.CharField(source="supplier.name", read_only=True)
    supplier_contact_name = serializers.CharField(
        source="supplier.contact_name",
        read_only=True,
    )
    supplier_phone = serializers.CharField(source="supplier.phone", read_only=True)
    supplier_email = serializers.CharField(source="supplier.email", read_only=True)
    supplier_address = serializers.CharField(source="supplier.address", read_only=True)
    landed_cost_total = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    discount_codes = serializers.ListField(
        child=serializers.CharField(allow_blank=False, trim_whitespace=True),
        required=False,
        allow_empty=True,
    )
    applied_discounts = serializers.SerializerMethodField()
    supplier_reference = serializers.CharField(
        source="supplier_invoice_number",
        required=False,
        allow_blank=True,
        trim_whitespace=True,
    )
    can_return = serializers.SerializerMethodField()
    can_refund = serializers.SerializerMethodField()
    can_exchange = serializers.SerializerMethodField()
    # See PurchaseOrderListSerializer: one rule, answered server-side.
    is_editable = serializers.SerializerMethodField()
    paid_total = serializers.DecimalField(max_digits=10, decimal_places=2, read_only=True)
    credit_applied_total = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    adjustment_credit_total = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    balance_due = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        read_only=True,
    )
    payment_status = serializers.CharField(read_only=True)
    is_overdue = serializers.BooleanField(read_only=True)
    # What was actually paid against this order, and out of which bank. The
    # details screen showed a "paid" total and nothing behind it, so a shop
    # reconciling a statement had the figure but not the movements it is made
    # of — and, with two banks, no way to tell which one is short.
    #
    # Already prefetched with its account (``PurchaseOrderViewSet``), so this
    # costs no query per row.
    payments = serializers.SerializerMethodField()
    attachments = serializers.SerializerMethodField()

    def get_payments(self, order) -> list:
        return SupplierPaymentSerializer(
            order.supplier_payments.all(), many=True
        ).data
    supplier_invoice_attachments = serializers.SerializerMethodField()

    class Meta:
        model = PurchaseOrder
        fields = [
            "id",
            "order_number",
            *DocumentLifecycleFields.LIFECYCLE_FIELDS,
            "supplier",
            "warehouse",
            "warehouse_name",
            "supplier_name",
            "supplier_contact_name",
            "supplier_phone",
            "supplier_email",
            "supplier_address",
            "supplier_invoice_number",
            "supplier_invoice_date",
            "supplier_reference",
            "status",
            "notes",
            "due_date",
            # The currency the SUPPLIER invoiced in. NULL = the shop's own,
            # which is every order that exists today. Every stored money column
            # on this order stays base currency regardless.
            "currency",
            "exchange_rate",
            "rate_effective_at",
            "rate_source",
            # Derived, for reconciling the screen against the paper invoice.
            "foreign_total",
            "acknowledge_cost_warnings",
            "removed_units",
            "lines",
            "receipts",
            "adjustments",
            "audit_events",
            "subtotal",
            "discount_codes",
            "discount_total",
            "extra_discount_amount",
            "applied_discounts",
            "landed_cost_entries",
            "landed_cost_allocation_method",
            "landed_cost_total",
            "total",
            "cancelled_total",
            "paid_total",
            "credit_applied_total",
            "adjustment_credit_total",
            "balance_due",
            "payment_status",
            "is_overdue",
            "payments",
            "attachments",
            "supplier_invoice_attachments",
            "can_return",
            "can_refund",
            "can_exchange",
            "is_editable",
            "submitted_at",
            "received_at",
            "created_at",
            "updated_at",
        ]
        read_only_fields = (
            "id",
            "order_number",
            "rate_effective_at",
            "rate_source",
            "foreign_total",
            "supplier_name",
            "supplier_contact_name",
            "supplier_phone",
            "supplier_email",
            "supplier_address",
            "status",
            "adjustments",
            "audit_events",
            "receipts",
            "subtotal",
            "discount_total",
            "applied_discounts",
            "landed_cost_total",
            "total",
            "cancelled_total",
            "paid_total",
            "credit_applied_total",
            "adjustment_credit_total",
            "balance_due",
            "payment_status",
            "is_overdue",
            "attachments",
            "supplier_invoice_attachments",
            "can_return",
            "can_refund",
            "can_exchange",
            "is_editable",
            "submitted_at",
            "received_at",
            "created_at",
            "updated_at",
        )
        validators = []

    def to_internal_value(self, data):
        if isinstance(data, dict):
            data = data.copy()
            reject_legacy_landed_cost_fields(data)
            prime_line_variants_into_context(self.context, data.get("lines"))
            legacy_number = data.get("supplier_reference")
            invoice_number = data.get("supplier_invoice_number")
            if (
                legacy_number is not None
                and invoice_number is not None
                and str(legacy_number).strip() != str(invoice_number).strip()
            ):
                raise serializers.ValidationError(
                    {
                        "supplier_reference": (
                            "Use supplier_invoice_number; legacy supplier_reference "
                            "must match when both are provided."
                        )
                    }
                )
            if legacy_number is not None and invoice_number is None:
                data["supplier_invoice_number"] = legacy_number
        return super().to_internal_value(data)

    def get_can_return(self, purchase_order):
        return self._can_adjust(purchase_order)

    def get_attachments(self, purchase_order):
        return self._attachment_summaries(purchase_order)

    def get_supplier_invoice_attachments(self, purchase_order):
        return self._attachment_summaries(
            purchase_order,
            role=Attachment.Role.SUPPLIER_INVOICE_SCAN,
        )

    def _attachment_summaries(self, purchase_order, role=None):
        cached = getattr(purchase_order, "_prefetched_objects_cache", {}).get(
            "attachments"
        )
        if cached is not None:
            attachments = [
                attachment
                for attachment in cached
                if attachment.status == Attachment.Status.ACTIVE
                and (role is None or attachment.role == role)
            ]
        else:
            queryset = purchase_order.attachments.active().select_related(
                "owner_content_type",
                "storage_volume",
                "created_by",
            )
            if role is not None:
                queryset = queryset.filter(role=role)
            attachments = list(queryset)
        return AttachmentSummarySerializer(
            attachments,
            many=True,
            context=self.context,
        ).data

    def get_applied_discounts(self, purchase_order):
        document_content_type = ContentType.objects.get_for_model(
            purchase_order,
            for_concrete_model=False,
        )
        discounts = AppliedDiscount.objects.filter(
            document_content_type=document_content_type,
            document_object_id=purchase_order.pk,
        )
        return [
            {
                "id": discount.pk,
                "rule_name": discount.rule_name,
                "coupon_code": discount.coupon_code,
                "source": discount.source,
                "scope": discount.scope,
                "value_type": discount.value_type,
                "value": f"{discount.value:.4f}",
                "discount_amount": f"{discount.discount_amount:.2f}",
                "allocations": discount.allocations,
                **rounding_metadata_payload(discount.metadata),
            }
            for discount in discounts
        ]

    def get_can_refund(self, purchase_order):
        return self._can_adjust(purchase_order)

    def get_can_exchange(self, purchase_order):
        return self._can_adjust(purchase_order)

    def get_is_editable(self, purchase_order):
        return purchase_order_is_editable(purchase_order)

    def _can_adjust(self, purchase_order):
        try:
            validate_purchase_order_adjustment_allowed(purchase_order)
        except serializers.ValidationError:
            return False
        return True

    def validate_lines(self, value):
        seen = set()
        repeated = []
        for line in value:
            variant = line["variant"]
            if variant.pk in seen and variant not in repeated:
                repeated.append(variant)
            seen.add(variant.pk)
        if repeated:
            # Arabic and naming the product: the app shows the server's own
            # sentence only when it is Arabic, and a bare "not saved" made a
            # buyer retry the same refused order twelve times.
            names = "، ".join(variant.full_name for variant in repeated)
            raise serializers.ValidationError(
                f"«{names}» في أكثر من سطر. احذف السطر الزائد وأضف كميته "
                "إلى السطر الآخر.",
                code="duplicate_variant",
            )
        return value

    def validate_discount_codes(self, value):
        normalized_codes = []
        for code in value:
            normalized = code.strip().upper()
            if normalized and normalized not in normalized_codes:
                normalized_codes.append(normalized)
        return normalized_codes

    def validate(self, attrs):
        supplier = attrs.get(
            "supplier",
            None if self.instance is None else self.instance.supplier,
        )
        invoice_number = attrs.get(
            "supplier_invoice_number",
            "" if self.instance is None else self.instance.supplier_invoice_number,
        )
        if supplier is not None and invoice_number:
            matches = PurchaseOrder.objects.filter(
                supplier=supplier,
                supplier_invoice_number=invoice_number,
            )
            if self.instance is not None:
                matches = matches.exclude(pk=self.instance.pk)
            if matches.exists():
                raise serializers.ValidationError(
                    {
                        "supplier_invoice_number": (
                            "Supplier invoice number already exists for this supplier."
                        )
                    }
                )
        # Convert BEFORE the cost guard runs. The guard compares a line's cost
        # against the variant's selling price, and both must be in the shop's
        # own currency for that comparison to mean anything — leaving the line
        # at 12 USD against an 82.20 LYD price would flag every foreign line as
        # a catastrophic loss.
        self._apply_supplier_currency(attrs)
        # Pop it here: it is an instruction to the validator, not a field on the
        # order, and create/update forward **validated_data to the model.
        acknowledged = attrs.pop("acknowledge_cost_warnings", False)
        self._guard_costs(attrs.get("lines"), acknowledged=acknowledged)
        return attrs

    def _apply_supplier_currency(self, attrs):
        """Derive each line's base ``unit_cost`` from what the supplier invoiced.

        The rate is taken from the payload when the client sent one (a shop that
        negotiated its own rate types it), otherwise from the order being edited,
        otherwise resolved once and frozen onto the order. It is never re-read
        afterwards: a purchase order records what the shop actually paid, and
        re-deriving its cost basis from today's rate would rewrite the margin on
        goods already sold.
        """
        currency = attrs.get(
            "currency",
            getattr(self.instance, "currency", None) if self.instance else None,
        )
        code = getattr(currency, "code", None) or getattr(currency, "pk", None)
        lines = attrs.get("lines") or []

        if not purchase_currency.is_foreign(code):
            for line in lines:
                line["unit_cost_in_currency"] = None
            attrs["exchange_rate"] = None
            attrs["rate_effective_at"] = None
            attrs["rate_source"] = ""
            return

        rate = attrs.get("exchange_rate")
        if rate is None and self.instance is not None:
            rate = self.instance.exchange_rate
        if rate is None:
            # Priced as of the SUPPLIER'S invoice date, not as of data entry.
            # An invoice billed on Tuesday and typed in on Sunday was priced at
            # Tuesday's rate; costing it at Sunday's misstates the cost basis by
            # however far the dinar moved in between.
            invoice_date = attrs.get(
                "supplier_invoice_date",
                getattr(self.instance, "supplier_invoice_date", None)
                if self.instance
                else None,
            )
            resolved = purchase_currency.resolve_order_rate(
                code, invoice_date=invoice_date
            )
            if resolved is None:
                raise serializers.ValidationError(
                    {
                        "exchange_rate": (
                            f"لا يوجد سعر صرف لـ {code}. أدخل سعر الصرف يدويًا "
                            "قبل حفظ أمر الشراء."
                        )
                    }
                )
            rate = resolved.rate
            attrs["exchange_rate"] = rate
            attrs["rate_effective_at"] = resolved.effective_at
            attrs["rate_source"] = resolved.source
        elif attrs.get("exchange_rate") is not None:
            # A rate the buyer typed. Stamp it as theirs so the provenance on
            # the document is honest about where the number came from.
            attrs["rate_source"] = fx_currencies.SOURCE_MANUAL
            attrs["rate_effective_at"] = timezone.now()

        try:
            purchase_currency.apply_order_currency(
                _CurrencyCarrier(code, rate), lines, rate=rate
            )
        except purchase_currency.PurchaseCurrencyError as error:
            raise serializers.ValidationError({"exchange_rate": str(error)}) from error

    def get_foreign_total(self, order):
        total = purchase_currency.foreign_order_total(order)
        return None if total is None else f"{total:.2f}"

    def _guard_costs(self, lines_data, *, acknowledged):
        """Refuse a cost that reads as a typo.

        Two different jobs behind one check. On the purchasing screen a buyer
        may confirm — clearance stock and thin margins are real. On the POS
        cash-purchase path the operator is a cashier with no way to judge or
        override the number, so the looser blocking thresholds apply and
        acknowledgement is ignored. The path is decided here rather than after
        validation so the 400 tells the app the truth about whether a confirm
        button leads anywhere.
        """
        if not lines_data:
            return
        blocking = bool(self.context.get("pos_cash_purchase"))
        thresholds = block_thresholds() if blocking else warn_thresholds()
        if blocking or not acknowledged:
            raise_cost_warnings(
                find_cost_anomalies(lines_data, thresholds=thresholds),
                blocking=blocking,
            )

    def create(self, validated_data):
        lines_data = validated_data.pop("lines", [])
        landed_cost_entries_data = validated_data.pop("landed_cost_entries", None)
        return save_purchase_order_with_lines(
            lines_data=lines_data,
            landed_cost_entries_data=landed_cost_entries_data,
            request=self.context.get("request"),
            **validated_data,
        )

    def update(self, instance, validated_data):
        lines_data = validated_data.pop("lines", None)
        landed_cost_entries_data = validated_data.pop("landed_cost_entries", None)
        return save_purchase_order_with_lines(
            purchase_order=instance,
            lines_data=lines_data,
            landed_cost_entries_data=landed_cost_entries_data,
            request=self.context.get("request"),
            **validated_data,
        )


class PurchaseReceiptLineInputSerializer(serializers.Serializer):
    line = serializers.PrimaryKeyRelatedField(
        queryset=PurchaseLine.objects.all(),
        required=False,
    )
    purchase_line = serializers.PrimaryKeyRelatedField(
        queryset=PurchaseLine.objects.all(),
        required=False,
    )
    quantity = _quantity_input_field(min_value=Decimal('0'), required=False)
    accepted_quantity = _quantity_input_field(min_value=Decimal('0'), required=False)
    quantity_received = _quantity_input_field(min_value=Decimal('0'), required=False)
    damaged_quantity = _quantity_input_field(min_value=Decimal('0'), required=False)
    quantity_damaged = _quantity_input_field(min_value=Decimal('0'), required=False)
    cancelled_quantity = _quantity_input_field(min_value=Decimal('0'), required=False)
    quantity_rejected = _quantity_input_field(min_value=Decimal('0'), required=False)
    expiry_date = serializers.DateField(required=False, allow_null=True)
    expiration_date = serializers.DateField(required=False, allow_null=True)
    expires_on = serializers.DateField(required=False, allow_null=True)
    notes = serializers.CharField(required=False, allow_blank=True, trim_whitespace=True)
    note = serializers.CharField(required=False, allow_blank=True, trim_whitespace=True)
    # Identified stock captured where the goods physically are. Absent on every
    # delivery of everything a shop counts rather than identifies.
    units = ReceiptUnitCaptureSerializer(many=True, required=False)
    batches = ReceiptBatchCaptureSerializer(many=True, required=False)

    def validate(self, attrs):
        line = attrs.get("line")
        purchase_line = attrs.get("purchase_line")
        if line is None and purchase_line is None:
            raise serializers.ValidationError(
                {"line": "Purchase line is required."}
            )
        if (
            line is not None
            and purchase_line is not None
            and line.pk != purchase_line.pk
        ):
            raise serializers.ValidationError(
                {"purchase_line": "Line aliases must reference the same purchase line."}
            )
        attrs["line"] = line or purchase_line
        attrs.pop("purchase_line", None)

        accepted_keys = [
            key
            for key in ("quantity", "accepted_quantity", "quantity_received")
            if key in attrs
        ]
        if len(accepted_keys) > 1:
            raise serializers.ValidationError(
                {
                    "accepted_quantity": (
                        "Use only one accepted quantity field per receipt line."
                    )
                }
            )
        attrs["accepted_quantity"] = (
            attrs.get("accepted_quantity")
            if "accepted_quantity" in attrs
            else attrs.get("quantity_received", attrs.get("quantity", 0))
        )
        attrs.pop("quantity", None)
        attrs.pop("quantity_received", None)

        if "quantity_damaged" in attrs:
            if (
                "damaged_quantity" in attrs
                and attrs["damaged_quantity"] != attrs["quantity_damaged"]
            ):
                raise serializers.ValidationError(
                    {"damaged_quantity": "Damaged quantity aliases must match."}
                )
            attrs["damaged_quantity"] = attrs["quantity_damaged"]
            attrs.pop("quantity_damaged", None)

        if "quantity_rejected" in attrs:
            if (
                "cancelled_quantity" in attrs
                and attrs["cancelled_quantity"] != attrs["quantity_rejected"]
            ):
                raise serializers.ValidationError(
                    {"cancelled_quantity": "Rejected quantity aliases must match."}
                )
            attrs["cancelled_quantity"] = attrs["quantity_rejected"]
            attrs.pop("quantity_rejected", None)

        expiry_keys = [
            key for key in ("expiry_date", "expiration_date", "expires_on") if key in attrs
        ]
        if len(expiry_keys) > 1:
            expiry_values = {attrs[key] for key in expiry_keys}
            if len(expiry_values) > 1:
                raise serializers.ValidationError(
                    {"expiry_date": "Expiry date aliases must match."}
                )
        if "expiration_date" in attrs:
            attrs["expiry_date"] = attrs["expiration_date"]
            attrs.pop("expiration_date", None)
        if "expires_on" in attrs:
            attrs["expiry_date"] = attrs["expires_on"]
            attrs.pop("expires_on", None)

        if "note" in attrs:
            attrs["notes"] = attrs.get("notes", attrs["note"])
            attrs.pop("note", None)
        return attrs


class PurchaseReceiptInputSerializer(serializers.Serializer):
    lines = PurchaseReceiptLineInputSerializer(many=True, allow_empty=False)
    notes = serializers.CharField(required=False, allow_blank=True, trim_whitespace=True)
    note = serializers.CharField(required=False, allow_blank=True, trim_whitespace=True)

    def validate(self, attrs):
        if "note" in attrs:
            attrs["notes"] = attrs.get("notes", attrs["note"])
            attrs.pop("note", None)
        purchase_order = self.context["purchase_order"]
        requested_by_line = {}
        for line_data in attrs["lines"]:
            line = line_data["line"]
            if line.purchase_order_id != purchase_order.pk:
                raise serializers.ValidationError(
                    {"lines": "Receipt line does not belong to this purchase order."}
                )
            if line.pk in requested_by_line:
                raise serializers.ValidationError(
                    {"lines": "Each purchase line can be received only once per receipt."}
                )
            requested_by_line[line.pk] = line_data

        validated_lines = []
        lines_by_id = {
            line.pk: line
            for line in PurchaseLine.objects.filter(
                pk__in=requested_by_line,
                purchase_order=purchase_order,
            )
            .select_related("variant", "variant__product")
            .prefetch_related("receipt_lines")
        }
        for line_id, line_data in requested_by_line.items():
            line = lines_by_id[line_id]
            accepted_quantity = line_data.get("accepted_quantity", 0)
            damaged_quantity = line_data.get("damaged_quantity", 0)
            cancelled_quantity = line_data.get("cancelled_quantity", 0)
            if accepted_quantity + damaged_quantity + cancelled_quantity <= 0:
                raise serializers.ValidationError(
                    {
                        "lines": (
                            "At least one received, damaged, or cancelled quantity "
                            "is required."
                        )
                    }
                )
            if cancelled_quantity > 0 and (
                accepted_quantity + damaged_quantity + cancelled_quantity
                > line.outstanding_quantity
            ):
                raise serializers.ValidationError(
                    {
                        "lines": (
                            "Cancelled quantity cannot exceed the outstanding "
                            "quantity after received and damaged quantities."
                        )
                    }
                )
            # Whether an expiry date is owed is decided per lot, inside the
            # receipt (``services.receipt_line_expiry``): only there are the
            # lots the delivery brought known.
            validated_lines.append(
                {
                    "line": line,
                    "accepted_quantity": accepted_quantity,
                    "damaged_quantity": damaged_quantity,
                    "cancelled_quantity": cancelled_quantity,
                    "allowed_over_receipt_quantity": max(
                        accepted_quantity
                        + damaged_quantity
                        - line.outstanding_quantity,
                        0,
                    ),
                    # Only what the client sent: the order's own date is a
                    # fallback the receipt weighs below the lots' real ones.
                    "expiry_date": line_data.get("expiry_date"),
                    "notes": line_data.get("notes", ""),
                    # The identifiers the receiver scanned. Validated above by
                    # the line serializer and then left behind here, so the
                    # endpoint received every handset as an unnamed
                    # placeholder (or refused it outright) while the service
                    # the tests call directly worked. Carried only when sent:
                    # a line that names nothing takes the order's plan, and an
                    # empty list is a receiver saying "none of those".
                    **{
                        key: line_data[key] or []
                        for key in ("units", "batches")
                        if key in line_data
                    },
                }
            )

        attrs["validated_lines"] = validated_lines
        return attrs


class PurchaseOrderAdjustmentLineInputSerializer(serializers.Serializer):
    line = serializers.PrimaryKeyRelatedField(queryset=PurchaseLine.objects.all())
    quantity = _quantity_input_field(min_value=Decimal('0.001'))
    # Which articles go back. A serial line must name its handsets — by unit id
    # (a number) or by the scanned code (a string); a lot line may name the
    # lots it leaves from, and otherwise goes earliest-expiry first.
    units = serializers.ListField(
        child=serializers.JSONField(), required=False, allow_empty=True
    )
    batches = serializers.ListField(
        child=serializers.JSONField(), required=False, allow_empty=True
    )


def _returned_unit_ids(line, base_quantity, picks):
    """The units one returned line names, as ids, or a refusal in Arabic.

    Refused here, before anything is locked, so the buyer is told which handset
    is missing rather than reading the ledger's own backstop. The service still
    re-checks each unit under its lock (in stock, this product, this place).
    """
    ids = []
    for item in picks:
        if isinstance(item, dict):
            item = item.get("id") or item.get("code") or ""
        if isinstance(item, bool):
            continue
        if isinstance(item, int):
            ids.append(item)
            continue
        code = str(item).strip()
        if not code:
            continue
        unit = tracking.find_live_unit(code, variant=line.variant)
        if unit is None:
            raise serializers.ValidationError(
                {"detail": f"لا توجد وحدة في المخزون بالمعرّف {code}."}
            )
        ids.append(unit.pk)
    count = int(base_quantity)
    if Decimal(count) != base_quantity:
        raise serializers.ValidationError(
            {"detail": "الأصناف المسلسلة تُرجَع للمورد بأعداد صحيحة فقط."}
        )
    if not ids:
        raise serializers.ValidationError(
            {
                "detail": (
                    "حدّد الوحدات المُرجَعة للمورد — هذا الصنف مسلسل "
                    "ولا يُرجَع بالكمية فقط."
                ),
                "line": line.pk,
            }
        )
    if len(ids) != count or len(set(ids)) != len(ids):
        raise serializers.ValidationError(
            {
                "detail": f"تم تحديد {len(set(ids))} وحدة لكمية قدرها {count}.",
                "line": line.pk,
            }
        )
    return ids


class PurchaseOrderReplacementLineInputSerializer(serializers.Serializer):
    variant = serializers.PrimaryKeyRelatedField(
        queryset=ProductVariant.objects.all(),
    )
    quantity = _quantity_input_field(min_value=Decimal('0.001'))
    unit_cost = serializers.DecimalField(
        max_digits=10,
        decimal_places=2,
        min_value=Decimal("0.00"),
    )
    # What arrived, scanned the way a receipt scans it. Optional: a handset
    # nobody scanned waits on the missing-identifier list, and a lot nobody
    # named gets a generated one — but a serial-and-lot product needs its lot.
    units = ReceiptUnitCaptureSerializer(many=True, required=False)
    batches = ReceiptBatchCaptureSerializer(many=True, required=False)

    def validate(self, attrs):
        variant = attrs.get("variant")
        if variant is None:
            raise serializers.ValidationError({"variant": "Variant is required."})
        attrs["variant"] = variant
        return attrs


class PurchaseOrderAdjustmentInputSerializer(serializers.Serializer):
    lines = PurchaseOrderAdjustmentLineInputSerializer(many=True, allow_empty=False)
    reason = serializers.CharField(required=False, allow_blank=True, trim_whitespace=True)
    settlement_method = serializers.ChoiceField(
        choices=PurchaseOrderAdjustment.SettlementMethod.choices,
        required=False,
        allow_blank=True,
    )
    adjustment_type = PurchaseOrderAdjustment.AdjustmentType.RETURN

    def validate(self, attrs):
        purchase_order = self.context["purchase_order"]
        validate_purchase_order_adjustment_allowed(purchase_order)

        requested_by_line = {}
        picks_by_line = {}
        for line_data in attrs["lines"]:
            line = line_data["line"]
            if line.purchase_order_id != purchase_order.pk:
                raise serializers.ValidationError(
                    {"lines": "Adjustment line does not belong to this purchase order."}
                )
            requested_by_line[line.pk] = (
                requested_by_line.get(line.pk, 0) + line_data["quantity"]
            )
            picks = picks_by_line.setdefault(line.pk, {"units": [], "batches": []})
            picks["units"].extend(line_data.get("units") or [])
            picks["batches"].extend(line_data.get("batches") or [])

        lines_by_id = {
            line.pk: line
            for line in PurchaseLine.objects.filter(
                pk__in=requested_by_line,
                purchase_order=purchase_order,
            ).select_related("variant", "variant__product")
        }
        validated_lines = []
        identified = {}
        named_units = set()
        for line_id, quantity in requested_by_line.items():
            line = lines_by_id[line_id]
            if quantity > line.adjustable_quantity:
                raise serializers.ValidationError(
                    {
                        "lines": (
                            f"Cannot adjust more than {line.adjustable_quantity} "
                            "remaining items."
                        )
                    }
                )
            validated_lines.append((line, quantity))
            picks = picks_by_line[line_id]
            if tracking.tracks_units(tracking.mode_of(line.variant)):
                unit_ids = _returned_unit_ids(
                    line, line.to_base_quantity(quantity), picks["units"]
                )
                if named_units.intersection(unit_ids):
                    raise serializers.ValidationError(
                        {"detail": "الوحدة نفسها مُختارة في أكثر من سطر."}
                    )
                named_units.update(unit_ids)
                identified[line_id] = {"units": unit_ids}
            elif picks["batches"]:
                identified[line_id] = {"batches": picks["batches"]}

        attrs["validated_lines"] = validated_lines
        attrs["identified"] = identified
        attrs["settlement_method"] = self._settlement_method(attrs)
        return attrs

    def _settlement_method(self, attrs):
        settlement_method = attrs.get("settlement_method", "")
        if settlement_method:
            return settlement_method
        if self.adjustment_type == PurchaseOrderAdjustment.AdjustmentType.RETURN:
            return PurchaseOrderAdjustment.SettlementMethod.SUPPLIER_CREDIT
        if self.adjustment_type == PurchaseOrderAdjustment.AdjustmentType.REFUND:
            return PurchaseOrderAdjustment.SettlementMethod.REFUND
        return ""

    def save(self, **kwargs):
        return adjust_purchase_order_items(
            purchase_order=self.context["purchase_order"],
            adjustment_type=self.adjustment_type,
            lines=self.validated_data["validated_lines"],
            replacement_lines=None,
            reason=self.validated_data.get("reason", ""),
            request=self.context.get("request"),
            settlement_method=self.validated_data.get("settlement_method", ""),
            identified=self.validated_data.get("identified"),
        )


class PurchaseOrderReturnSerializer(PurchaseOrderAdjustmentInputSerializer):
    adjustment_type = PurchaseOrderAdjustment.AdjustmentType.RETURN


class PurchaseOrderRefundSerializer(PurchaseOrderAdjustmentInputSerializer):
    adjustment_type = PurchaseOrderAdjustment.AdjustmentType.REFUND


class PurchaseOrderExchangeSerializer(PurchaseOrderAdjustmentInputSerializer):
    adjustment_type = PurchaseOrderAdjustment.AdjustmentType.EXCHANGE
    replacement_lines = PurchaseOrderReplacementLineInputSerializer(
        many=True,
        required=False,
        allow_empty=False,
    )

    def to_internal_value(self, data):
        if isinstance(data, dict) and "replacement_items" in data:
            data = data.copy()
            if (
                "replacement_lines" in data
                and data["replacement_lines"] != data["replacement_items"]
            ):
                raise serializers.ValidationError(
                    {
                        "replacement_items": (
                            "Use replacement_lines; aliases must match when both are provided."
                        )
                    }
                )
            data.setdefault("replacement_lines", data["replacement_items"])
        return super().to_internal_value(data)

    def validate(self, attrs):
        attrs = super().validate(attrs)
        replacement_lines = attrs.get("replacement_lines")
        if replacement_lines is None:
            replacement_lines = [
                self._like_for_like_replacement(line, quantity)
                for line, quantity in attrs["validated_lines"]
            ]
        attrs["validated_replacement_lines"] = [
            (
                line_data["variant"],
                line_data["quantity"],
                line_data["unit_cost"],
            )
            for line_data in replacement_lines
        ]
        # Index-aligned with the lines above. A scanned row's own cost is
        # dropped: a replacement is worth what the shelf says (see
        # ``record_purchase_replacement_stock_movements``), and a per-handset
        # cost would only be refused for not adding up to it.
        attrs["replacement_identified"] = [
            {
                "units": [
                    {key: value for key, value in row.items() if key != "unit_cost"}
                    for row in line_data.get("units") or []
                ],
                "batches": [
                    {key: value for key, value in row.items() if key != "unit_cost"}
                    for row in line_data.get("batches") or []
                ],
            }
            for line_data in replacement_lines
        ]
        return attrs

    @staticmethod
    def _like_for_like_replacement(line, quantity):
        """The replacement an exchange sends back when the caller names no prices.

        A replacement line carries no unit — it is keyed by variant alone, and
        ``record_purchase_replacement_stock_movements`` adds its ``quantity``
        straight to ``quantity_on_hand``. So both its quantity and its unit cost
        are **per base unit**, while the outbound purchase line it mirrors is in
        the line's purchase unit (a carton of 24). Sending the pack figures
        through unconverted took 24 base units out and put 1 back.
        """
        amount = purchase_adjustment_line_amount(line, quantity)
        base_quantity = line.to_base_quantity(quantity)
        unit_cost = (
            (amount / base_quantity).quantize(Decimal("0.01"))
            if base_quantity > 0
            else Decimal("0.00")
        )
        return {
            "variant": line.variant,
            "quantity": base_quantity,
            "unit_cost": unit_cost,
        }

    def save(self, **kwargs):
        return adjust_purchase_order_items(
            purchase_order=self.context["purchase_order"],
            adjustment_type=self.adjustment_type,
            lines=self.validated_data["validated_lines"],
            replacement_lines=self.validated_data["validated_replacement_lines"],
            reason=self.validated_data.get("reason", ""),
            request=self.context.get("request"),
            settlement_method=self.validated_data.get("settlement_method", ""),
            identified=self.validated_data.get("identified"),
            replacement_identified=self.validated_data.get("replacement_identified"),
        )


class SupplierPaymentSerializer(serializers.ModelSerializer):
    supplier_name = serializers.CharField(source="supplier.name", read_only=True)
    purchase_order_number = serializers.SerializerMethodField()
    # The balance on the supplier's account this payment settles, when it is
    # not an order (an opening balance, an adjustment). Its number is what a
    # proof of payment and the payments hub name it by.
    balance_entry_number = serializers.SerializerMethodField()
    created_by_username = serializers.CharField(
        source="created_by.username",
        read_only=True,
    )
    # Named on the payment so the purchase-order details screen can say which
    # of the shop's banks the money actually left, with that bank's own mark —
    # the same row the invoice details screen draws for a sale.
    money_account_name = serializers.CharField(
        source="money_account.name", read_only=True, default=""
    )
    money_account_bank_slug = serializers.CharField(
        source="money_account.bank_slug", read_only=True, default=""
    )
    money_account_bank_name = serializers.CharField(
        source="money_account.bank_name", read_only=True, default=""
    )

    class Meta:
        model = SupplierPayment
        fields = [
            "id",
            "supplier",
            "supplier_name",
            "purchase_order",
            "purchase_order_number",
            "balance_entry",
            "balance_entry_number",
            "amount",
            "method",
            "reference",
            "notes",
            "paid_at",
            "money_account",
            "money_account_name",
            "money_account_bank_slug",
            "money_account_bank_name",
            "register_session",
            "cash_movement",
            "created_by_username",
            "created_at",
            "updated_at",
        ]
        # The drawer linkage is set only by the POS cash-purchase service —
        # a manually recorded payment never claims a register pay-out.
        read_only_fields = (
            "id",
            "supplier_name",
            "purchase_order_number",
            "balance_entry_number",
            "money_account_name",
            "money_account_bank_slug",
            "money_account_bank_name",
            "register_session",
            "cash_movement",
            "created_by_username",
            "created_at",
            "updated_at",
        )

    def get_purchase_order_number(self, payment):
        if payment.purchase_order_id is None:
            return None
        return payment.purchase_order.order_number

    def get_balance_entry_number(self, payment):
        if payment.balance_entry_id is None:
            return None
        return payment.balance_entry.number

    def validate(self, attrs):
        # ``paid_at`` is caller-supplied, so a supplier payment can be dated
        # into a month that has already been closed and reported.
        request = self.context.get("request")
        assert_period_open(
            attrs.get("paid_at", getattr(self.instance, "paid_at", None)),
            user=getattr(request, "user", None),
            entity_type="supplier_payment",
            entity_id=getattr(self.instance, "pk", None),
            action="purchasing.supplier_payment",
        )
        if "money_account" in attrs:
            from apps.payments.serializers import validate_bank_money_account

            # The same rule the till enforces, and for the same reason: money
            # that left by card or transfer left a named bank, and money that
            # left the drawer did not leave a bank at all.
            validate_bank_money_account(
                attrs["money_account"],
                attrs.get("method", getattr(self.instance, "method", None)),
            )
        return super().validate(attrs)

    def create(self, validated_data):
        request = self.context.get("request")
        created_by = (
            request.user
            if request is not None and request.user.is_authenticated
            else None
        )
        return create_supplier_payment(created_by=created_by, **validated_data)


class PurchaseSuggestionSerializer(serializers.Serializer):
    """One suggestion chip: a product the buyer is likely to add next, and — only
    when the shop's own history actually supports one — the quantity to add it in.

    Read-only projection of a :class:`SupplierPurchaseHabit` row; the ranking and
    every support threshold live in :mod:`apps.purchasing.suggestions`.
    """

    variant = serializers.IntegerField()
    product = serializers.IntegerField()
    product_name = serializers.CharField()
    variant_name = serializers.CharField(allow_blank=True)
    sku = serializers.CharField(allow_blank=True)
    # Null whenever this shop's quantities for the pair are not repeatable
    # enough to state — the client then offers the product with no quantity
    # rather than inventing one.
    suggested_quantity = serializers.DecimalField(
        max_digits=12, decimal_places=3, allow_null=True
    )
    unit = serializers.CharField(allow_blank=True)
    unit_factor = serializers.DecimalField(max_digits=18, decimal_places=6)
    unit_cost = serializers.DecimalField(
        max_digits=10, decimal_places=2, allow_null=True
    )
    # Per BASE unit, the same definition the last-cost endpoint returns, so the
    # client can seed its cost cache from a suggestion without ever disagreeing
    # with a fetched value.
    base_unit_cost = serializers.DecimalField(
        max_digits=10, decimal_places=2, allow_null=True
    )
    reason = serializers.CharField()
    reason_variant = serializers.IntegerField(allow_null=True)
    score = serializers.FloatField()
    evidence = serializers.DictField()


class PurchaseUsualBasketSerializer(serializers.Serializer):
    available = serializers.BooleanField()
    line_count = serializers.IntegerField()
    items = PurchaseSuggestionSerializer(many=True)


class PurchaseSuggestionResponseSerializer(serializers.Serializer):
    supplier = serializers.IntegerField()
    enabled = serializers.BooleanField()
    version = serializers.IntegerField()
    items = PurchaseSuggestionSerializer(many=True)
    usual_basket = PurchaseUsualBasketSerializer()
