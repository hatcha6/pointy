import { useQuery } from "@tanstack/react-query";
import { api } from "./api";
import { count, money } from "./format";
import type { Tone } from "./labels";
import { dayCount, pct } from "./segments";

// «دفتر كروت» behavioral personas (relay/internal/traits): what kind of buyer
// each customer is, beside the segment that says where they stand. A
// customer can hold several, or none. Internal: never shown to customers.

export type PersonaKey =
  | "burned"
  | "overdue"
  | "hesitant"
  | "routine"
  | "deal_seeker"
  | "brand_loyal"
  | "explorer"
  | "gamer"
  | "connected"
  | "traveler"
  | "provider"
  | "possible_reseller"
  | "big_ticket"
  | "credit_user"
  | "night_owl";

export type Persona = { key: PersonaKey; values: Record<string, string> };

export type Share = { key: string; share: number };
export type Ratio = { value: number; raw: number; n: number };

/** One customer, read (relay traits.Profile). */
export type CustomerTraits = {
  customer_id: string;
  attempts: number;
  orders: number;
  visits: number;
  rhythm?: {
    gap_days: number;
    spread_days: number;
    regularity?: number;
    next_at: string;
    late_days: number;
    overdue: boolean;
  };
  brands: Share[];
  interests: Share[];
  brand_focus?: number;
  variety?: number;
  new_brands: number;
  deals?: Ratio;
  unpaid?: Ratio;
  minutes_to_pay?: number;
  methods: Share[];
  credit_share: number;
  refunds: number;
  burned: boolean;
  last_refund_at?: string;
  channel?: string;
  ticket: number;
  ticket_index: number;
  dayparts: Share[];
  weekend: number;
  recipients: number;
  recipients_30: number;
  campaign?: string;
  heard_from?: string;
  personas: Persona[];
};

export type ForYouPick = { brand: string; score: number; why: "again" | "together" | "popular" };

export type PersonaStats = { key: PersonaKey; customers: number; reachable: number; segments: Record<string, number> };

export type TraitsAnswer = {
  generated_at: string;
  personas: PersonaStats[];
  base: { deals: number; unpaid: number; median_ticket: number };
  rules: Record<string, number>;
};

export function useTraits() {
  return useQuery({
    queryKey: ["cards", "traits"],
    queryFn: () => api.get<TraitsAnswer>("/v1/customers/admin/traits"),
    staleTime: 60_000,
  });
}

/** Every persona: its name, tone, what it means and what to do about it. */
export const personaInfo: Record<PersonaKey, { label: string; tone: Tone; about: string; play: string }> = {
  burned: {
    label: "تضرّر من طلب",
    tone: "danger",
    about: "آخر طلب دفعه لم تصله بطاقته، ولم يستلم شيئاً بعده.",
    play: "اعتذار شخصي من الفريق ورصيد صغير قبل أي عرض عام: ثقته هي ما يحتاج إصلاحاً.",
  },
  overdue: {
    label: "تأخر عن عادته",
    tone: "warning",
    about: "تجاوز موعد شرائه المعتاد بأكثر من المعتاد في تفاوته.",
    play: "تذكير بالبطاقة نفسها التي يشتريها عادة، قبل أي خصم.",
  },
  hesitant: {
    label: "متردد عند الدفع",
    tone: "warning",
    about: "يبدأ طلبات كثيرة ولا يدفعها.",
    play: "تذكير الطلب غير المدفوع يكفي، ولا يذكر طريقة دفع بعينها. راجع أخطاء الدفع في طلباته.",
  },
  routine: {
    label: "منتظم",
    tone: "success",
    about: "يشتري على فترات ثابتة تقريباً.",
    play: "ذكّره في موعده المعتاد بالبطاقة نفسها؛ لا يحتاج خصماً.",
  },
  deal_seeker: {
    label: "يتبع العروض",
    tone: "info",
    about: "العروض والخصومات وراء معظم طلباته، أكثر من بقية الزبائن.",
    play: "يستجيب للعروض؛ اجعلها بحدّ أدنى للطلب حتى لا تدعم ما كان سيشتريه أصلاً.",
  },
  brand_loyal: {
    label: "وفيّ لعلامة",
    tone: "success",
    about: "علامة واحدة هي كل ما يشتريه تقريباً.",
    play: "أخبره بما يخص علامته فقط (عرض، فئة جديدة)؛ غيرها لا يهمه.",
  },
  explorer: {
    label: "يجرّب الجديد",
    tone: "info",
    about: "يشتري من علامات كثيرة، أو جرّب علامات جديدة مؤخراً.",
    play: "إشعار «جديد على الرف» يناسبه أكثر من غيره.",
  },
  gamer: {
    label: "لاعب",
    tone: "info",
    about: "الألعاب هي أغلب ما يشتريه.",
    play: "عروض الألعاب والمواسم (إصدارات، بطولات) والباقات التي تجمع شدّات مع رصيد.",
  },
  connected: {
    label: "شحن وإنترنت",
    tone: "info",
    about: "شحن الرصيد والإنترنت هما أغلب ما يشتريه.",
    play: "حاجة متكررة: تذكير في موعده، وباقة الإنترنت قبل نفادها.",
  },
  traveler: {
    label: "مسافر",
    tone: "info",
    about: "اشترى شريحة eSIM.",
    play: "عروض eSIM قبل مواسم السفر، والوجهة نفسها إن تكررت.",
  },
  provider: {
    label: "يشتري لغيره",
    tone: "info",
    about: "يرسل البطاقات إلى حسابات عدة، غالباً لعائلته أو أصدقائه.",
    play: "الحسابات المحفوظة والباقات تناسبه؛ عرض «اشحن لأكثر من رقم».",
  },
  possible_reseller: {
    label: "قد يكون بائعاً",
    tone: "warning",
    about: "أرسل إلى حسابات كثيرة مختلفة خلال شهر.",
    play: "راجعه بنفسك: قد يناسبه حساب متجر في دفتر بأسعار التجّار بدل التطبيق.",
  },
  big_ticket: {
    label: "طلبات كبيرة",
    tone: "money",
    about: "متوسط طلبه أعلى بكثير من متوسط الزبائن.",
    play: "اعرض عليه الفئات الكبيرة أولاً؛ خصم بنسبة يكلّف هنا أكثر من خصم بمبلغ.",
  },
  credit_user: {
    label: "يدفع بالرصيد",
    tone: "neutral",
    about: "يدفع معظم طلباته برصيده في التطبيق.",
    play: "أبقِ رصيده ظاهراً، وذكّره به حين يبقى فيه ما يكفي لطلب.",
  },
  night_owl: {
    label: "يشتري ليلاً",
    tone: "neutral",
    about: "أغلب طلباته بين العاشرة ليلاً والخامسة صباحاً.",
    play: "لا ترسل له في الصباح؛ المساء هو وقته.",
  },
};

export const personaOrder: PersonaKey[] = [
  "burned",
  "overdue",
  "hesitant",
  "routine",
  "deal_seeker",
  "brand_loyal",
  "explorer",
  "gamer",
  "connected",
  "traveler",
  "provider",
  "possible_reseller",
  "big_ticket",
  "credit_user",
  "night_owl",
];

export function isPersona(key: string): key is PersonaKey {
  return key in personaInfo;
}

export function personaLabel(key: string): string {
  return isPersona(key) ? personaInfo[key].label : key;
}

/**
 * A count with its noun in Arabic agreement: forms are [one, two, 3–10, 11+]
 * ("طلب واحد", "طلبان", "طلبات", "طلباً"); one and two stand without a number.
 */
export function counted(n: number, [one, two, few, many]: [string, string, string, string]): string {
  if (n === 1) return one;
  if (n === 2) return two;
  return `${count(n)} ${n >= 3 && n <= 10 ? few : many}`;
}

export const nouns = {
  order: ["طلب واحد", "طلبان", "طلبات", "طلباً"],
  orderOf: ["طلب واحد", "طلبين", "طلبات", "طلباً"],
  account: ["حساب واحد", "حسابين", "حسابات", "حساباً"],
  brand: ["علامة واحدة", "علامتين", "علامات", "علامة"],
  minute: ["دقيقة", "دقيقتين", "دقائق", "دقيقة"],
  customer: ["زبون واحد", "زبونان", "زبائن", "زبوناً"],
} satisfies Record<string, [string, string, string, string]>;

/** Times as many, for a ratio like 2.4. */
export function times(value: number): string {
  return `${Math.round(value * 10) / 10}×`;
}

/** Why one customer holds a persona, in their own numbers. brandName names a brand key. */
export function personaWhy(persona: Persona, brandName: (key: string) => string = (key) => key): string {
  const v = persona.values;
  const n = (key: string) => Number(v[key] ?? 0);
  switch (persona.key) {
    case "burned":
      return `آخر طلب دفعه لم تصله بطاقته (${count(n("refunds"))} استرجاع خلال ستة أشهر).`;
    case "overdue":
      return `يشتري كل ${dayCount(n("gap_days"))} عادة، وتأخر ${dayCount(n("late_days"))} عن موعده.`;
    case "hesitant":
      return `لم يدفع ${pct(n("unpaid"))} من ${counted(n("checkouts"), nouns.orderOf)} بدأها.`;
    case "routine":
      return `يشتري كل ${dayCount(n("gap_days"))} بانتظام (${pct(n("regularity"))}).`;
    case "deal_seeker":
      return `${pct(n("deals"))} من ${counted(n("orders"), nouns.orderOf)} كانت بعرض أو خصم.`;
    case "brand_loyal":
      return `${pct(n("share"))} من طلباته من ${brandName(v.brand ?? "")}.`;
    case "explorer":
      return `اشترى من ${counted(n("brands"), nouns.brand)}${n("new_brands") ? `، منها ${counted(n("new_brands"), nouns.brand)} جديدة خلال 60 يوماً` : ""}.`;
    case "gamer":
      return `${pct(n("share"))} من طلباته ألعاب.`;
    case "connected":
      return `${pct(n("share"))} من طلباته شحن رصيد وإنترنت.`;
    case "traveler":
      return `${pct(n("share"))} من طلباته شرائح eSIM.`;
    case "provider":
      return `أرسل إلى ${counted(n("recipients"), nouns.account)} مختلفة.`;
    case "possible_reseller":
      return `أرسل إلى ${counted(n("recipients_30"), nouns.account)} مختلفة خلال 30 يوماً.`;
    case "big_ticket":
      return `متوسط طلبه ${money(v.ticket ?? "0")}، نحو ${times(n("index"))} متوسط الزبائن.`;
    case "credit_user":
      return `${pct(n("share"))} من طلباته دُفعت برصيده.`;
    case "night_owl":
      return `${pct(n("share"))} من طلباته بين العاشرة ليلاً والخامسة صباحاً.`;
  }
  return "";
}

export const interestLabel: Record<string, string> = {
  games: "ألعاب",
  connectivity: "شحن وإنترنت",
  digital: "اشتراكات وبطاقات رقمية",
  travel: "eSIM",
  bundles: "باقات",
};

export const daypartLabel: Record<string, string> = {
  morning: "صباحاً",
  afternoon: "ظهراً",
  evening: "مساءً",
  night: "ليلاً",
};

export const pickWhyLabel: Record<ForYouPick["why"], string> = {
  again: "يشتريها عادة",
  together: "يشتريها من يشبهونه",
  popular: "الأكثر طلباً مؤخراً",
};
