import {
  Languages,
  Flag,
  Activity,
  ClipboardList,
  BellRing,
  Megaphone,
  ChartPie,
  TicketPercent,
  ReceiptText,
  UserRound,
  BadgeCheck,
  BookOpen,
  Boxes,
  Coins,
  CreditCard,
  Gauge,
  Home,
  KeyRound,
  NotebookPen,
  Package,
  MessageSquare,
  PercentCircle,
  Rocket,
  Settings,
  ShoppingBag,
  Smartphone,
  Store,
  Tag,
  TrendingUp,
  Truck,
  Users,
  Wallet,
  Wallet2,
} from "lucide-react";
import type { LucideIcon } from "lucide-react";

export type NavItem = { to: string; label: string; icon: LucideIcon; hint: string; badge?: "topups" | "purchases" | "urgent" };
/** A group with an id folds away; it opens on its own when the page you are on, or a badge, is inside. */
export type NavGroup = { id?: string; label?: string; items: NavItem[] };

export const navGroups: NavGroup[] = [
  {
    items: [
      { to: "/", label: "الرئيسية", icon: Home, hint: "نظرة عامة وما يحتاج انتباهك", badge: "urgent" },
      { to: "/shops", label: "المتاجر", icon: Store, hint: "الاشتراكات والمحافظ والاتصال، وإنشاء متجر" },
    ],
  },
  {
    label: "المال",
    items: [
      { to: "/finance", label: "الأرباح والخسائر", icon: TrendingUp, hint: "هل نربح؟ الدخل والمصروف لكل فترة" },
      { to: "/ledger", label: "دفتر الحسابات", icon: NotebookPen, hint: "تسجيل مصروف أو دخل، وكل القيود" },
      { to: "/topups", label: "عمليات الشحن", icon: Wallet, hint: "شحن المحافظ عبر دفع ومراجعتها", badge: "topups" },
      { to: "/wallets", label: "المحافظ", icon: Wallet2, hint: "أرصدة كل المتاجر وإعداد بوابة الدفع" },
    ],
  },
  {
    label: "الخدمات",
    items: [
      { to: "/purchases", label: "عمليات البطاقات", icon: CreditCard, hint: "عمليات البطاقات والشحن والفواتير", badge: "purchases" },
      { to: "/company", label: "مشتريات الشركة", icon: ShoppingBag, hint: "شراء بطاقة أو شحن أو فاتورة لنا، أو للبيع نقداً" },
      { to: "/sms", label: "الرسائل النصية", icon: MessageSquare, hint: "الاستهلاك والسجل والإعداد" },
      { to: "/moamalat", label: "معاملات", icon: BadgeCheck, hint: "جلسات التحقق من البطاقات في كل متجر" },
    ],
  },
  {
    id: "cards-app",
    label: "تطبيق دفتر كروت",
    items: [
      { to: "/cards/customers", label: "الزبائن", icon: UserRound, hint: "من دخل التطبيق وما اشتراه ورصيده وأجهزته" },
      { to: "/cards/orders", label: "طلبات التطبيق", icon: ReceiptText, hint: "كل ما اشتراه الزبائن، وحالة كل طلب" },
      { to: "/cards/reports", label: "البلاغات", icon: Flag, hint: "مشكلة أبلغ عنها زبون في طلب، وردّنا عليها" },
      { to: "/cards/segments", label: "شرائح الزبائن", icon: ChartPie, hint: "من يشتري وكيف، وما تجلبه كل شريحة وما يستحق أن تفعله" },
      { to: "/cards/personas", label: "سلوك الزبائن", icon: Activity, hint: "ما نوع كل مشترٍ: منتظم، متردد، يتبع العروض، يشتري لغيره… ولماذا" },
      { to: "/cards/follow-ups", label: "متابعة الزبائن", icon: ClipboardList, hint: "من تضرر من طلب، ومن يتردد في الدفع، ومن قد يكون تاجراً: لمتابعة شخصية" },
      { to: "/cards/nudges", label: "التذكيرات التلقائية", icon: BellRing, hint: "إشعارات يرسلها النظام وحده: مراقبة أولاً، ثم إرسال مع مجموعة للقياس" },
      { to: "/cards/offers", label: "عروض الشرائح", icon: TicketPercent, hint: "خصومات لشرائح مختارة، ونتائج كل عرض" },
      { to: "/cards/campaigns", label: "الحملات", icon: Megaphone, hint: "روابط ورموز الإعلانات، ومن أين جاء الزبائن" },
      { to: "/cards/bundles", label: "الباقات", icon: Package, hint: "بطاقتان أو أكثر بسعر أقل: شدّات مع رصيد خط الزبون" },
      { to: "/cards/esim-promos", label: "عروض eSIM", icon: Tag, hint: "خصومات مؤقتة على باقات الشرائح الإلكترونية" },
      { to: "/cards/notifications", label: "الإشعارات", icon: BellRing, hint: "رسالة لكل المستخدمين أو لتطبيق واحد" },
      { to: "/cards/shelf", label: "رف تطبيقات الهاتف", icon: Smartphone, hint: "الألعاب وبطاقات الهدايا في تطبيقي الآيفون وجوجل بلاي" },
      { to: "/cards/translations", label: "ترجمة الكتالوج", icon: Languages, hint: "أسماء البطاقات وأصنافها بالإنجليزية والفرنسية في التطبيق" },
    ],
  },
  {
    id: "catalog",
    label: "إعداد البطاقات",
    items: [
      { to: "/catalog", label: "الكتالوج", icon: BookOpen, hint: "ما تراه المتاجر، ونشر نسخة جديدة" },
      { to: "/stock", label: "مخزون البطاقات", icon: Boxes, hint: "أكواد اشتريناها بأنفسنا، تُباع قبل الموردين" },
      { to: "/suppliers", label: "الموردون", icon: Truck, hint: "عروض الموردين والمقارنة والأرصدة" },
      { to: "/margins", label: "الأسعار والأرباح", icon: Coins, hint: "تكلفتنا وربحنا وربح المتجر وسعر الزبون لكل صنف" },
      { to: "/pricing", label: "التسعير", icon: PercentCircle, hint: "سعر الدولار والهوامش ونشر الإعدادات" },
      { to: "/services", label: "الشحن والفواتير", icon: Smartphone, hint: "دليل المشغّلين والمفوترين وحساب سعر" },
    ],
  },
  {
    id: "system",
    label: "النظام",
    items: [
      { to: "/system", label: "حالة النظام", icon: Gauge, hint: "العُقد والأنفاق والطلبات الآن، وقاعدة البيانات وRedis" },
      { to: "/fleet", label: "التحديثات", icon: Rocket, hint: "الإصدارات والقنوات وحزم التحديث" },
      { to: "/licenses", label: "مفاتيح الترخيص", icon: KeyRound, hint: "إصدار مفاتيح تفعيل المتاجر الجديدة" },
      { to: "/operators", label: "المشغّلون", icon: Users, hint: "من يدخل اللوحة وأجهزتهم" },
      { to: "/activity", label: "سجل العمليات", icon: Activity, hint: "كل ما نُفّذ من اللوحة وبيد من" },
      { to: "/settings", label: "الإعدادات", icon: Settings, hint: "حسابات الاستلام، التنبيهات، التكاملات، بوابة الدفع" },
    ],
  },
];

export const allNav: NavItem[] = navGroups.flatMap((g) => g.items);

/** Settings sections, found by the palette under their own names. */
export const settingsLinks: { to: string; label: string; hint: string }[] = [
  { to: "/settings?section=bank", label: "حسابات استلام التحويلات", hint: "الإعدادات · IBAN ورقم الحساب الذي تحوّل إليه المتاجر" },
  { to: "/settings?section=gateway", label: "بوابة الدفع", hint: "الإعدادات · دفع: الطرق والحدود" },
  { to: "/settings?section=alerts", label: "التنبيهات", hint: "الإعدادات · قناة ntfy للهواتف" },
  { to: "/settings?section=integrations", label: "التكاملات", hint: "الإعدادات · إيقاف تكامل في كل المتاجر" },
];

export const pageTitles: Record<string, string> = Object.fromEntries(allNav.map((n) => [n.to, n.label]));
