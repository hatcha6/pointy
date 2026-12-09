import { useQuery } from "@tanstack/react-query";
import { api, qs } from "./api";
import type { Tone } from "./labels";

// «دفتر كروت»: the company's own card app, its customers and what they bought
// (/v1/customers/admin/…).

export type CardCustomer = {
  id: string;
  phone: string;
  created_at: string;
  last_sign_in_at: string;
  deleted_at?: string;
  blocked_at?: string;
  blocked_reason?: string;
  orders: number;
  delivered: number;
  spent: string;
  last_order_at?: string;
  credit: string;
  devices: number;
  push_devices: number;
  platforms?: string;
  last_seen_at?: string;
  /** Their segment (lib/segments.ts); none for a blocked or deleted account. */
  rfm?: string;
  /** Their behavioral personas (lib/personas.ts). */
  personas?: string[];
};

export type CardCustomerStats = {
  customers: number;
  new_7d: number;
  active_30d: number;
  buyers: number;
  blocked: number;
  with_push: number;
  spent: string;
  open_orders: number;
  orders_30d: number;
  credit_owed: string;
};

export type CardOrder = {
  id: string;
  customer_id: string;
  customer_phone?: string;
  channel: string;
  item: string;
  brand: string;
  name: string;
  quantity: number;
  unit_price: string;
  total: string;
  credit_used: string;
  amount_due: string;
  fee: string;
  /** What Dafa kept of the payment; empty on orders from before it was recorded. */
  gateway_fee?: string;
  /** What a segment offer (offer_id) took off total. */
  discount?: string;
  offer_id?: string;
  method?: string;
  payer_hint?: string;
  payment_id?: string;
  checkout_url?: string;
  otp_attempts: number;
  status: string;
  error_code?: string;
  error_detail?: string;
  /** Dafa's latest refusal on the payment: code · fault · the bank's words. */
  payment_error?: string;
  payment_error_at?: string;
  purchase_id?: string;
  late_paid?: boolean;
  test_mode: boolean;
  review?: boolean;
  created_at: string;
  updated_at: string;
  paid_at?: string;
  completed_at?: string;
  /** What the customer typed for a card sent to an account (a player ID). */
  account?: Record<string, string>;
  /** What its cards cost the company in dinars, and what the company kept of
   *  the total: only on a real order that was delivered. */
  cost_lyd?: string;
  profit?: string;
};

export type CardCreditEntry = {
  id: string;
  kind: string;
  amount: string;
  order_id?: string;
  test_mode: boolean;
  created_at: string;
  note?: string;
  actor?: string;
};

export type CardDevice = {
  id: string;
  device_name: string;
  platform: string;
  created_at: string;
  last_seen_at: string;
  expires_at: string;
  push: boolean;
};

export type CardNotification = {
  id: string;
  audience: string;
  customer_id?: string;
  title: string;
  body: string;
  link?: string;
  campaign?: string;
  sent_by?: string;
  devices: number;
  sent: number;
  failed: number;
  error?: string;
  created_at: string;
  /** Customers it waits for, each at their own hour; those the weekly cap left out. */
  scheduled?: number;
  capped?: number;
};

/** Where one customer came from: the campaign that brought them, their answer. */
export type CardAttribution = {
  campaign_code?: string;
  campaign_via?: string;
  campaign_at?: string;
  heard_from?: string;
  heard_from_at?: string;
};

export type CardCustomerDetail = {
  customer: CardCustomer;
  attribution?: CardAttribution | null;
  sessions: CardDevice[];
  credit: { balance: string; entries: CardCreditEntry[] };
  orders: CardOrder[];
  notifications: CardNotification[];
  /** Their segment, and the rhythm it was read from; null for none. */
  segment?: { key: string; orders: number; recent_orders: number; revenue: string; cycle_days: number; due_ratio: number; high_value: boolean } | null;
  /** How they buy (lib/personas.ts), and the brands to put in front of them; null on an older relay. */
  traits?: import("./personas").CustomerTraits | null;
  for_you?: import("./personas").ForYouPick[] | null;
  /** What they were pushed in 30 days, and the week's marketing against the cap. */
  pushes?: import("./engagement").CustomerPushes | null;
};

const BASE = "/v1/customers/admin";

export const cardKeys = {
  all: ["cards"],
  summary: ["cards", "summary"],
  shelf: ["cards", "shelf"],
  translations: ["cards", "translations"],
  bundles: ["cards", "bundles"],
  customers: (filter: Record<string, string>) => ["cards", "customers", filter],
  customer: (id: string) => ["cards", "customer", id],
  orders: (filter: Record<string, string>) => ["cards", "orders", filter],
  notifications: (filter: Record<string, string>) => ["cards", "notifications", filter],
  campaigns: ["cards", "campaigns"],
  esimPromos: ["cards", "esim-promos"],
  reports: (filter: Record<string, string>) => ["cards", "reports", filter],
};

export function useCardSummary() {
  return useQuery({
    queryKey: cardKeys.summary,
    queryFn: () => api.get<{ stats: CardCustomerStats; push_configured: boolean }>(`${BASE}/summary`),
    staleTime: 30_000,
  });
}

export function useCardCustomers(filter: Record<string, string>) {
  return useQuery({
    queryKey: cardKeys.customers(filter),
    queryFn: () => api.get<{ customers: CardCustomer[]; total: number }>(`${BASE}/customers${qs(filter)}`),
    placeholderData: (previous) => previous,
  });
}

export function useCardCustomer(id: string) {
  return useQuery({
    queryKey: cardKeys.customer(id),
    queryFn: () => api.get<CardCustomerDetail>(`${BASE}/customers/${encodeURIComponent(id)}`),
  });
}

export function useCardOrders(filter: Record<string, string>) {
  return useQuery({
    queryKey: cardKeys.orders(filter),
    queryFn: () => api.get<{ orders: CardOrder[] }>(`${BASE}/orders${qs(filter)}`),
    placeholderData: (previous) => previous,
    refetchInterval: 30_000,
  });
}

export function useCardNotifications(filter: Record<string, string>) {
  return useQuery({
    queryKey: cardKeys.notifications(filter),
    queryFn: () =>
      api.get<{ notifications: CardNotification[]; push_configured: boolean }>(`${BASE}/notifications${qs(filter)}`),
  });
}

/** What the store builds (iPhone, Google Play) do with the cards the stores reserve for their own billing. */
export type CardMobileGiftCards = "hidden" | "web_only" | "sell";

/** `ios_gift_cards` keeps its name from when only the iPhone followed it. */
export type CardShelf = { ios_gift_cards: CardMobileGiftCards; actor?: string; updated_at?: string };

/** One Arabic string of the app's catalog (GET /v1/customers/admin/translations). */
export type CatalogSource = {
  id: string;
  kind: "category" | "country" | "brand" | "target" | "item" | "bundle";
  field: string;
  context?: string;
  arabic: string;
  hash: string;
  /** What the relay serves when nobody translated it (country names, face values). */
  defaults?: Record<string, string>;
};

export type CatalogTranslation = {
  id: string;
  lang: string;
  text: string;
  source_hash: string;
  actor?: string;
  updated_at: string;
  /** Written from Arabic that has since changed: the app shows the Arabic until it is written again. */
  stale: boolean;
  orphan?: boolean;
};

export type CatalogTranslations = {
  languages: string[];
  sources: CatalogSource[];
  translations: CatalogTranslation[];
  editable: boolean;
};

export function useCatalogTranslations() {
  return useQuery({
    queryKey: cardKeys.translations,
    queryFn: () => api.get<CatalogTranslations>(`${BASE}/translations`),
  });
}

export function useCardShelf() {
  return useQuery({
    queryKey: cardKeys.shelf,
    queryFn: () => api.get<{ shelf: CardShelf }>(`${BASE}/shelf`),
  });
}

export const cardOrderStatus: Record<string, { label: string; tone: Tone }> = {
  awaiting_payment: { label: "بانتظار الدفع", tone: "warning" },
  paid: { label: "مدفوع", tone: "info" },
  fulfilling: { label: "قيد التسليم", tone: "info" },
  delivered: { label: "تم التسليم", tone: "success" },
  refunded: { label: "أُعيد للرصيد", tone: "neutral" },
  cancelled: { label: "ملغى", tone: "neutral" },
  failed: { label: "فشل", tone: "danger" },
  expired: { label: "انتهت مهلته", tone: "neutral" },
};

/** The app build an order or a notification belongs to. */
export const cardChannel: Record<string, string> = {
  ios: "آيفون",
  play: "جوجل بلاي",
  apk: "أندرويد (من الموقع)",
  web: "الويب",
};

export const cardAudience: Record<string, string> = {
  all: "كل المستخدمين",
  ios: "تطبيق الآيفون",
  play: "أندرويد من جوجل بلاي",
  apk: "أندرويد من الموقع",
  customer: "زبون واحد",
};

export const cardCreditKind: Record<string, string> = {
  order: "دفع طلب",
  release: "إرجاع حجز",
  refund: "استرداد طلب",
  late_payment: "دفعة متأخرة",
  adjustment: "تعديل يدوي",
  campaign: "مكافأة حملة",
};

export const cardPlatform: Record<string, string> = {
  ios: "آيفون",
  android: "أندرويد",
  web: "متصفح",
};

/** "218912345678" → "091 234 5678": the number as Libyans write it. */
export function libyanPhone(stored: string | undefined): string {
  if (!stored) return "—";
  const national = stored.startsWith("218") ? "0" + stored.slice(3) : stored;
  return national.length === 10 ? `${national.slice(0, 3)} ${national.slice(3, 6)} ${national.slice(6)}` : national;
}

/** Customers a campaign or an answer brought, and what they bought. */
export type CardAcquisition = {
  customers: number;
  buyers: number;
  spent: string;
  /** Customers with a delivered card paid with money through Dafa (not credit alone): what an ad is judged by. */
  payers: number;
  /** What Dafa collected for those cards, fees left out. */
  paid: string;
};

export type CardCampaignKind = "ad" | "creator" | "billboard" | "flyer" | "referral" | "other";

export type CardCampaign = CardAcquisition & {
  id: string;
  code: string;
  name: string;
  /** What customers read, when set («أحمد», «ملصق الجامعة»). */
  display_name?: string;
  kind: CardCampaignKind;
  note?: string;
  landing: string;
  active: boolean;
  /** Credit each new customer it brings gets ("0.000": none), to at most reward_limit (0: no cap), until reward_until. */
  reward: string;
  reward_limit: number;
  reward_until?: string;
  rewarded: number;
  rewards_given: string;
  /** What it cost so far (ad spend, a creator's fee), typed in by the operator. */
  ad_cost: string;
  /** (ad_cost + rewards_given) ÷ payers; absent when it cost nothing or nobody paid yet. */
  cost_per_payer?: string;
  created_by?: string;
  created_at: string;
  updated_at: string;
  /** Link opens by platform: ios, android, web, app. */
  clicks: Record<string, number>;
};

export type CardCampaignReport = {
  campaigns: CardCampaign[];
  no_campaign: CardAcquisition;
  heard_from: (CardAcquisition & { answer: string })[];
  unanswered: CardAcquisition;
  generated_at: string;
};

export function useCardCampaigns() {
  return useQuery({
    queryKey: cardKeys.campaigns,
    queryFn: () => api.get<{ report: CardCampaignReport }>(`${BASE}/campaigns`),
    refetchInterval: 60_000,
  });
}

/** A campaign's link: what the ad, the post or the QR code points at. */
export function campaignLink(code: string): string {
  return `https://cards.dftr.ly/go/${code}`;
}

export const cardCampaignKind: Record<CardCampaignKind, string> = {
  ad: "إعلان ممول",
  creator: "صانع محتوى",
  billboard: "لوحة إعلانية",
  flyer: "ملصق أو منشور",
  referral: "دعوة صديق",
  other: "أخرى",
};

/** The answers the app offers to «من أين سمعت عن دفتر كروت؟», as it words them. */
export const cardHeardFrom: Record<string, string> = {
  facebook: "فيسبوك",
  instagram: "إنستغرام",
  tiktok: "تيك توك",
  whatsapp: "واتساب",
  friend: "صديق أو قريب",
  shop: "محل",
  billboard: "لوحة إعلانية",
  store_search: "البحث في المتجر",
  other: "غير ذلك",
};

/** How a campaign's code reached the customer. */
export const cardAttributionVia: Record<string, string> = {
  link: "فتح الرابط",
  code: "كتب الرمز",
  referrer: "رابط جوجل بلاي",
  web: "رابط الموقع",
};

/** A customer reporting a problem with an order, and our reply. */
export type CardReport = {
  id: string;
  order_id: string;
  customer_id: string;
  reason: string;
  note?: string;
  status: "open" | "resolved";
  reply?: string;
  resolved_by?: string;
  created_at: string;
  resolved_at?: string;
};

export type CardReportView = { report: CardReport; order?: CardOrder };

export function useCardReports(filter: Record<string, string>) {
  return useQuery({
    queryKey: cardKeys.reports(filter),
    queryFn: () => api.get<{ reports: CardReportView[] }>(`${BASE}/reports${qs(filter)}`),
    placeholderData: (previous) => previous,
    refetchInterval: 30_000,
  });
}

/** What the customer said went wrong, as the app offered it. */
export const cardReportReason: Record<string, string> = {
  not_arrived: "لم يصل الشحن",
  wrong_account: "وصل إلى حساب آخر",
  wrong_amount: "الكمية غير صحيحة",
  other: "مشكلة أخرى",
};

/** A time-boxed discount on the eSIM shelf; `destination` empty is every destination. */
export type EsimPromo = {
  id: string;
  destination?: string;
  percent: number;
  badge?: string;
  starts_at: string;
  ends_at: string;
  state: "running" | "scheduled" | "ended";
  /** How many plans it really cuts, and how many the relay's floor holds back. */
  plans_cut?: number;
  plans_held?: number;
};

export type EsimPromoAnswer = {
  promos: EsimPromo[];
  actor?: string;
  updated_at?: string;
  max_percent: number;
  destinations: { key: string; name: string; kind: string; country?: string; from_price?: string }[];
};

export function useEsimPromos() {
  return useQuery({
    queryKey: cardKeys.esimPromos,
    queryFn: () => api.get<EsimPromoAnswer>(`${BASE}/esim-promos`),
  });
}

/** Cards sold together for less (/v1/customers/admin/bundles). */
export type CardBundleTier = { key: string; saving: string; parts: string[][] };
export type CardBundle = {
  key: string;
  name: string;
  tagline: string;
  rank: number;
  /** Art by choice: the brands picked in the parts the buyer picks in, joined by commas ("libyana"). */
  art: Record<string, string>;
  tiers: CardBundleTier[];
  actor?: string;
  updated_at?: string;
};

export function useCardBundles() {
  return useQuery({
    queryKey: cardKeys.bundles,
    queryFn: () => api.get<{ bundles: CardBundle[]; issues?: Record<string, string[]> }>(`${BASE}/bundles`),
  });
}

/** One card a part offers, as the relay prices it now. */
export type BundleItemView = {
  item: string;
  brand: string;
  brand_name: string;
  label: string;
  name: string;
  logo: string;
  price: string;
  cost: string;
  found: boolean;
  available: boolean;
  reason?: string;
  to_account: boolean;
  web_only: string[];
};

/** One size with one pick: what it sells and makes. */
export type BundleChoiceView = {
  pick: string[];
  choice: string;
  label: string;
  apart: string;
  price: string;
  saving: string;
  cost: string;
  margin: string;
  margin_percent: string;
  warnings: string[];
};

export type BundleEvaluation = {
  tiers: { key: string; saving: string; parts: BundleItemView[][]; choices: BundleChoiceView[]; warnings: string[]; broken: string[] }[];
  choices: string[];
  warnings: string[];
  channels: Record<string, number>;
};
