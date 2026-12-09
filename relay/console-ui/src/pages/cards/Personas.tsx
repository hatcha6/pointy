import { useMemo } from "react";
import { Activity, Lightbulb, Users } from "lucide-react";
import { useRouter } from "../../lib/router";
import { count, money } from "../../lib/format";
import { Badge, Card, Empty } from "../../components/ui";
import { DataTable, Stacked, type Column } from "../../components/DataTable";
import { Unavailable } from "../../components/Unavailable";
import { pct, segmentInfo, segmentLabel, type SegmentKey } from "../../lib/segments";
import { personaInfo, personaOrder, useTraits, type PersonaStats } from "../../lib/personas";

/**
 * «دفتر كروت»'s customers by how they behave: each persona's size, who it
 * reaches, which segments it falls in, and what to do with it. Beside the
 * segments page: a segment says where a customer stands, a persona what kind
 * of buyer they are, and a customer can hold several.
 */
export function Personas() {
  const { navigate } = useRouter();
  const answer = useTraits();
  const data = answer.data;
  const rows = useMemo(() => {
    const by = new Map((data?.personas ?? []).map((p) => [p.key, p]));
    return personaOrder.map((key) => by.get(key) ?? { key, customers: 0, reachable: 0, segments: {} });
  }, [data]);
  const rule = (key: string) => data?.rules[key] ?? 0;

  const columns: Column<PersonaStats>[] = [
    {
      key: "persona",
      header: "السلوك",
      mobile: "title",
      cell: (p) => <Stacked title={<Badge tone={personaInfo[p.key].tone}>{personaInfo[p.key].label}</Badge>} sub={personaInfo[p.key].about} />,
    },
    { key: "customers", header: "الزبائن", align: "end", mobile: "trailing", cell: (p) => (p.customers ? count(p.customers) : <span className="faint">—</span>) },
    { key: "reach", header: "يصلهم إشعار", align: "end", wideOnly: true, cell: (p) => (p.customers ? count(p.reachable) : <span className="faint">—</span>) },
    {
      key: "segments",
      header: "في الشرائح",
      wideOnly: true,
      cell: (p) => {
        const top = Object.entries(p.segments)
          .sort((a, b) => b[1] - a[1])
          .slice(0, 3);
        return top.length ? (
          <span className="row" style={{ gap: 4, flexWrap: "wrap" }}>
            {top.map(([key, n]) => (
              <Badge key={key} tone={key in segmentInfo ? segmentInfo[key as SegmentKey].tone : "neutral"}>
                {segmentLabel(key)} {count(n)}
              </Badge>
            ))}
          </span>
        ) : (
          <span className="faint">—</span>
        );
      },
    },
    {
      key: "play",
      header: "ما يناسبهم",
      mobile: "subtitle",
      cell: (p) => (
        <span className="muted">
          <Lightbulb width={12} /> {personaInfo[p.key].play}
        </span>
      ),
    },
  ];

  return (
    <>
      <div className="page-head">
        <div className="titles">
          <h1>سلوك الزبائن</h1>
          <p>
            ما نوع المشتري الذي أمامك: منتظم أم متردد، يتبع العروض أم وفيّ لعلامة، يشتري لنفسه أم لغيره. الشريحة تقول أين يقف الزبون، والسلوك يقول
            كيف يشتري، وقد يجمع الزبون أكثر من سلوك. للاستخدام الداخلي فقط، ولا يراه الزبون.
          </p>
        </div>
      </div>

      {answer.isError ? (
        <Card>
          <Unavailable feature="customers" error={answer.error} onRetry={() => void answer.refetch()} />
        </Card>
      ) : (
        <div className="stack">
          <Card tight title="السلوكيات" hint={<Activity width={14} />}>
            <DataTable
              rows={rows}
              columns={columns}
              rowKey={(p) => p.key}
              onRowClick={(p) => p.customers && navigate(`/cards/customers?persona=${p.key}`)}
              loading={answer.isLoading}
              pageSize={0}
              empty={<Empty icon={<Users />} title="لا زبائن بعد" />}
            />
          </Card>

          {data && (
            <Card title="كيف يُقرأ السلوك">
              <ul className="plain-list muted">
                <li>
                  من كل طلب بدأه الزبون خلال آخر {count(rule("window_days"))} يوماً، المدفوع وغير المدفوع: الطلب المتروك يقول عن المشتري ما يقوله
                  الطلب المُسلَّم.
                </li>
                <li>
                  لا يُقرأ سلوك من قليل: نسب العلامات والعروض ووقت الشراء تحتاج {count(rule("min_orders"))} طلبات، والانتظام{" "}
                  {count(rule("min_gaps"))} فترات بين أيام الشراء، والتردد {count(rule("min_attempts"))} طلبات انتهت.
                </li>
                <li>
                  النسب تُقرّب من متوسط كل الزبائن حتى تكثر طلبات الزبون (كأن له {count(rule("prior_strength"))} طلبات بمتوسط الجميع): طلبان
                  بخصم لا يجعلان أحداً «يتبع العروض». الآن {pct(data.base.deals)} من كل الطلبات بعرض، و{pct(data.base.unpaid)} من الطلبات لا تُدفع،
                  ومتوسط الطلب {money(data.base.median_ticket)}.
                </li>
                <li>
                  «تأخر عن عادته» بإيقاعه هو: متأخر عن موعده المعتاد بأكثر من ضعف تفاوته المعتاد. «قد يكون بائعاً»: أرسل إلى{" "}
                  {count(rule("reseller_to_30"))} حسابات مختلفة أو أكثر خلال 30 يوماً.
                </li>
                <li>الحسابات التي تُرسل إليها البطاقات تُقرأ ببصمة لا يمكن عكسها، لا بالرقم نفسه. لا يُستنتج جنس أو دين أو حالة مالية.</li>
              </ul>
            </Card>
          )}
        </div>
      )}
    </>
  );
}
