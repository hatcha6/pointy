"""An order that names one product on two lines is refused in Arabic, by name.

Field telemetry, النسيم, 29 November 2026: a double tap on a catalog tile put
the same cable on two draft lines. The server refused the order with an
English sentence the app does not show, so the buyer saw a bare "not sent" and
retried the same order twelve times in eight minutes. The refusal stays — it is
right — but it now says which product is repeated, in the shop's language.
"""

from decimal import Decimal

from django.contrib.auth import get_user_model
from django.contrib.auth.models import Group
from django.test import TestCase
from django.urls import reverse
from rest_framework import status
from rest_framework.test import APIClient

from apps.catalog.testing import create_product_with_default_variant
from apps.core.roles import MANAGER_GROUP, ensure_role_groups

from .models import PurchaseOrder, Supplier


class DuplicateVariantLineTests(TestCase):
    def setUp(self):
        ensure_role_groups()
        self.client = APIClient()
        user = get_user_model().objects.create_user(username="buyer", password="pass")
        user.groups.add(Group.objects.get(name=MANAGER_GROUP))
        self.client.force_authenticate(user=user)
        self.supplier = Supplier.objects.create(name="شركة الموردين")

    def _variant(self, name, sku):
        return create_product_with_default_variant(
            sku=sku, barcode="", name=name, unit_price=Decimal("10.00")
        ).default_variant

    def test_repeated_variant_is_refused_naming_the_product_in_arabic(self):
        cable = self._variant("كابل شحن تايب سي", "3019")
        other = self._variant("سماعة بلوتوث", "2984")

        response = self.client.post(
            reverse("purchaseorder-list"),
            {
                "supplier": self.supplier.pk,
                "lines": [
                    {"variant": cable.pk, "quantity": "3", "unit_cost": "5.00"},
                    {"variant": other.pk, "quantity": "4", "unit_cost": "22.00"},
                    {"variant": cable.pk, "quantity": "1", "unit_cost": "4.50"},
                ],
            },
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        message = str(response.data["lines"][0])
        self.assertIn("كابل شحن تايب سي", message)
        self.assertNotIn("سماعة بلوتوث", message)
        self.assertEqual(response.data["lines"][0].code, "duplicate_variant")
        self.assertFalse(PurchaseOrder.objects.exists())
