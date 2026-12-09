import { useMemo } from "react";
import { Lightbulb, Sparkles, Activity } from "lucide-react";
import { date, money } from "../../lib/format";
import { label, method as methodLabel } from "../../lib/labels";
import { useCatalogItems } from "../../lib/picker";
import { dayCount, pct } from "../../lib/segments";
import {
  daypartLabel,
  interestLabel,
  personaInfo,
  personaWhy,
  pickWhyLabel,
  counted,
  nouns,
  times,
  type CustomerTraits,
  type ForYouPick,
  type Share,
} from "../../lib/personas";
import { Link } from "../../lib/router";
import { Badge, Card, Empty } from "../ui";

/** A brand key's name from the catalog, eSIMs and bundles by their keys. */
export function useBrandName() {
  const catalog = useCatalogItems();
  const names = useMemo(() => new Map((catalog.data?.brands ?? []).map((b) => [b.key, b.name])), [catalog.data]);
  return (key: string) => {
    if (key === "esim") return "eSIM";
    if (key.startsWith("esim:")) return `eSIM ${key.slice(5).toUpperCase()}`;
    if (key.startsWith("bundle:")) return `باقة ${key.slice(7)}`;
    return names.get(key) ?? key;
  };
}

function shares(list: Share[], name: (key: string) => string, most = 3): string {
  if (list.length === 0) return "—";
  return list
    .slice(0, most)
    .map((s) => `${name(s.key)} ${pct(s.share)}`)
    .join("، ");
}

/**
 * How one customer buys (relay/internal/traits): the personas they hold and
 * why, the figures behind them, and the brands to put in front of them.
 */
export function CustomerBehavior({ traits, forYou }: { traits?: CustomerTraits | null; forYou?: ForYouPick[] | null }) {
  const brandName = useBrandName();
  if (!traits) {
    return (
      <Card>
        <Empty icon={<Activity />} title="لا قراءة لسلوكه">
          الخادم لا يقرأ السلوك بعد، أو الحساب موقوف أو محذوف.
        </Empty>
      </Card>
    );
  }
  if (traits.attempts === 0) {
    return (
      <Card>
        <Empty icon={<Activity />} title="لم يبدأ أي طلب خلال ستة أشهر">
          يُقرأ السلوك من طلباته، المدفوعة وغير المدفوعة.
        </Empty>
      </Card>
    );
  }
  const r = traits.rhythm;
  const method = (key: string) => (key === "credit" ? "الرصيد" : label(methodLabel, key));
  const facts: [string, React.ReactNode][] = [
    [
      "ما قرأناه",
      `بدأ ${counted(traits.attempts, nouns.order)} في آخر ستة أشهر، وصله منها ${traits.orders ? counted(traits.orders, nouns.order) : "لا شيء"}${traits.visits > 1 ? ` في ${dayCount(traits.visits)} مختلفة` : ""}`,
    ],
    [
      "إيقاعه",
      r ? (
        <>
          كل {dayCount(r.gap_days)} تقريباً
          {r.regularity != null ? ` · انتظام ${pct(Math.max(0, r.regularity))}` : ""} · الطلب القادم{" "}
          {r.late_days > 0 ? <Badge tone={r.overdue ? "warning" : "neutral"}>متأخر {dayCount(r.late_days)}</Badge> : `حوالي ${date(r.next_at)}`}
        </>
      ) : (
        <span className="muted">يلزم طلبان في يومين مختلفين</span>
      ),
    ],
    ["اهتماماته", shares(traits.interests, (k) => interestLabel[k] ?? k)],
    [
      "العلامات",
      <>
        {shares(traits.brands, brandName)}
        {traits.variety != null && <span className="muted"> · تنوّع {pct(traits.variety)}</span>}
      </>,
    ],
    ["العروض", traits.deals ? `${pct(traits.deals.raw)} من طلباته بعرض أو خصم` : <span className="muted">يلزم 3 طلبات</span>],
    [
      "عند الدفع",
      <>
        {traits.unpaid ? `لم يدفع ${pct(traits.unpaid.raw)} مما بدأ` : "—"}
        {traits.minutes_to_pay != null && ` · يدفع خلال ${counted(Math.max(1, Math.round(traits.minutes_to_pay)), nouns.minute)} عادة`}
      </>,
    ],
    ["يدفع بـ", shares(traits.methods, method)],
    ["متوسط طلبه", traits.ticket ? `${money(traits.ticket)}${traits.ticket_index ? ` (${times(traits.ticket_index)} متوسط الزبائن)` : ""}` : "—"],
    [
      "متى يشتري",
      traits.dayparts.length ? `${shares(traits.dayparts, (k) => daypartLabel[k] ?? k, 2)} · الجمعة والسبت ${pct(traits.weekend)}` : <span className="muted">يلزم 3 طلبات</span>,
    ],
    [
      "يرسل إلى",
      traits.recipients
        ? `${counted(traits.recipients, nouns.account)}${traits.recipients > 1 ? " مختلفة" : ""} (${traits.recipients_30 ? counted(traits.recipients_30, nouns.account) : "لا شيء"} خلال 30 يوماً)`
        : "بطاقات برموز، لا حسابات",
    ],
  ];

  return (
    <div className="stack">
      <Card title="سلوكه ولماذا" hint={<Activity width={14} />}>
        {traits.personas.length === 0 ? (
          <p className="muted">لا سلوك واضح بعد: يلزم المزيد من الطلبات لقراءة ثابتة.</p>
        ) : (
          <div className="insights">
            {traits.personas.map((persona) => {
              const info = personaInfo[persona.key];
              if (!info) return null;
              return (
                <div className="insight" key={persona.key}>
                  <div className="insight-body">
                    <Link to={`/cards/customers?persona=${persona.key}`}>
                      <Badge tone={info.tone}>{info.label}</Badge>
                    </Link>
                    <p>{personaWhy(persona, brandName)}</p>
                    <p className="insight-action">
                      <Lightbulb width={14} /> {info.play}
                    </p>
                  </div>
                </div>
              );
            })}
          </div>
        )}
      </Card>

      <Card title="كيف يشتري">
        <dl className="facts">
          {facts.map(([name, value]) => (
            <div className="fact" key={name}>
              <dt>{name}</dt>
              <dd>{value}</dd>
            </div>
          ))}
        </dl>
      </Card>

      <Card title="ما يُعرض له أولاً" hint={<Sparkles width={14} />}>
        {(forYou ?? []).length === 0 ? (
          <p className="muted">لا ترشيحات بعد.</p>
        ) : (
          <ol className="plain-list">
            {(forYou ?? []).map((pick) => (
              <li key={pick.brand} className="row" style={{ gap: 8 }}>
                <strong>{brandName(pick.brand)}</strong>
                <span className="muted">{pickWhyLabel[pick.why]}</span>
              </li>
            ))}
          </ol>
        )}
        <p className="faint" style={{ marginTop: 8 }}>
          ترتيب أولي لرفّ شخصي في التطبيق، لم يُفعّل للزبائن بعد: ما يشتريه عادة، ثم ما يشتريه من يشبهونه، ثم الأكثر طلباً.
        </p>
      </Card>
    </div>
  );
}
