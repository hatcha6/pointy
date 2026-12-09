import { useState } from "react";
import { BellRing, Eye, Power, Send, Sparkles } from "lucide-react";
import { Link } from "../../lib/router";
import { count, date } from "../../lib/format";
import { pct } from "../../lib/segments";
import { counted, nouns } from "../../lib/personas";
import { Badge, Button, Card, Empty, Notice, Segmented, TimeAgo } from "../../components/ui";
import { DataTable, type Column } from "../../components/DataTable";
import { Dialog } from "../../components/dialog";
import { useAction } from "../../components/guarded";
import { Unavailable } from "../../components/Unavailable";
import { useBrandName } from "../../components/cards/CustomerBehavior";
import {
  nudgeInfo,
  nudgeModeLabel,
  nudgeOutcomeLabel,
  useNudges,
  type NudgeMode,
  type NudgeRecord,
  type NudgeRule,
  type NudgeTally,
} from "../../lib/engagement";

/**
 * Pushes the relay sends by itself when a customer's behavior says one is
 * welcome. Each starts off; watched in shadow first (who it would choose,
 * sent to no one), then live, with a share held out at random so what it
 * does can be measured.
 */
export function Nudges() {
  const answer = useNudges();
  const brandName = useBrandName();
  const [changing, setChanging] = useState<{ rule: NudgeRule; mode: NudgeMode } | null>(null);
  const set = useAction({ invalidate: [["cards", "nudges"]], success: "تغيّر وضع التذكير", passkey: true });
  const data = answer.data;

  async function submit() {
    if (!changing) return;
    const done = await set.run("PUT", `/v1/customers/admin/nudges/${changing.rule.key}`, { mode: changing.mode });
    if (done) setChanging(null);
  }

  const columns: Column<NudgeRecord>[] = [
    { key: "rule", header: "التذكير", mobile: "title", cell: (n) => nudgeInfo[n.rule]?.label ?? n.rule },
    {
      key: "who",
      header: "الزبون",
      mobile: "subtitle",
      cell: (n) => (
        <>
          <Link to={`/cards/customers/${n.customer_id}`}>زبون</Link>
          {n.brand ? <span className="muted"> · {brandName(n.brand)}</span> : null}
        </>
      ),
    },
    {
      key: "outcome",
      header: "ما حدث",
      cell: (n) => <Badge tone={n.outcome === "scheduled" ? "success" : n.outcome === "held" ? "warning" : "neutral"}>{nudgeOutcomeLabel[n.outcome]}</Badge>,
    },
    { key: "when", header: "الوقت", mobile: "trailing", cell: (n) => <TimeAgo value={n.created_at} /> },
  ];

  return (
    <>
      <div className="page-head">
        <div className="titles">
          <h1>التذكيرات التلقائية</h1>
          <p>
            إشعار يرسله النظام وحده لمن يدل سلوكه على أنه يرحّب به. ابدأ كل تذكير بالمراقبة: يسجّل من كان سيختاره ولا يرسل لأحد. حين ترضى عمّن
            يختارهم، شغّله.
          </p>
        </div>
      </div>

      {answer.isError ? (
        <Card>
          <Unavailable feature="customers" error={answer.error} onRetry={() => void answer.refetch()} />
        </Card>
      ) : (
        <div className="stack">
          {data && (
            <Notice tone="info" icon={<BellRing />}>
              كل تذكير إشعار تسويقي: يصل الزبون في ساعته المعتادة بين 10 صباحاً و9 مساءً، ويُحسب من حد الأسبوع ({count(data.cap)} لكل زبون)، ولا
              يتكرر للزبون نفسه قبل {count(data.cooldown_days)} يوماً. لا يصل أبداً من يتردد في الدفع أو من رُدّ له آخر طلب.
            </Notice>
          )}
          {(data?.rules ?? []).map((rule) => (
            <Card
              key={rule.key}
              title={nudgeInfo[rule.key]?.label ?? rule.key}
              hint={<Badge tone={rule.mode === "live" ? "success" : rule.mode === "shadow" ? "info" : "neutral"}>{nudgeModeLabel[rule.mode]}</Badge>}
            >
              <div className="form">
                <p>
                  <strong>لمن:</strong> {nudgeInfo[rule.key]?.who}
                  <br />
                  <strong>يقول:</strong> {nudgeInfo[rule.key]?.says}
                </p>
                <p className="muted">
                  <Sparkles width={12} /> {rule.would_choose ? `لو جرى الآن لاختار ${counted(rule.would_choose, nouns.customer)}.` : "لو جرى الآن لما اختار أحداً."}
                  {rule.updated_at && rule.updated_by ? (
                    <>
                      {" "}آخر تغيير: <bdi>{rule.updated_by}</bdi>، {date(rule.updated_at)}.
                    </>
                  ) : null}
                </p>
                <div className="row" style={{ gap: 8, flexWrap: "wrap" }}>
                  <Tally label="مراقبة" tally={rule.shadow} days={data?.window_days ?? 3} />
                  <Tally label="أُرسل" tally={rule.sent} days={data?.window_days ?? 3} />
                  <Tally label={`مُستبعد للقياس (${count(rule.holdout_percent)}٪)`} tally={rule.held} days={data?.window_days ?? 3} />
                </div>
                <Segmented<NudgeMode>
                  value={rule.mode}
                  onChange={(mode) => mode !== rule.mode && setChanging({ rule, mode })}
                  options={[
                    { id: "off", label: nudgeModeLabel.off },
                    { id: "shadow", label: nudgeModeLabel.shadow },
                    { id: "live", label: nudgeModeLabel.live },
                  ]}
                />
              </div>
            </Card>
          ))}
          <Card tight title="آخر ما اختارته التذكيرات" hint="خلال 30 يوماً">
            <DataTable
              rows={data?.recent ?? []}
              columns={columns}
              rowKey={(n) => n.id}
              loading={answer.isLoading}
              empty={<Empty icon={<Eye />} title="لم يختر أي تذكير أحداً بعد" />}
            />
          </Card>
        </div>
      )}

      <Dialog
        open={!!changing}
        onClose={() => setChanging(null)}
        busy={set.busy}
        icon={changing?.mode === "live" ? <Send /> : changing?.mode === "shadow" ? <Eye /> : <Power />}
        title={changing ? `${nudgeInfo[changing.rule.key]?.label}: ${nudgeModeLabel[changing.mode]}؟` : ""}
        footer={
          <>
            <Button variant="primary" size="lg" onClick={() => void submit()} loading={set.busy}>
              تأكيد
            </Button>
            <Button size="lg" onClick={() => setChanging(null)} disabled={set.busy}>
              تراجع
            </Button>
          </>
        }
      >
        <p>
          {changing?.mode === "live"
            ? `يبدأ الإرسال: نحو ${counted(changing.rule.would_choose, nouns.customer)} الآن، ثم كل من يستحقه، دون أن يضغط أحد «إرسال». ${changing.rule.holdout_percent}٪ يُستبعدون عشوائياً لقياس الأثر.`
            : changing?.mode === "shadow"
              ? "يسجّل من كان سيختاره دون أن يرسل لأحد."
              : "يتوقف عن الاختيار والإرسال. ما جُدول لساعة زبون قبل الإيقاف يصله."}
        </p>
        {set.error && <p className="error-text">{set.error}</p>}
      </Dialog>
    </>
  );
}

/** How many a rule chose of one outcome, and of those old enough to tell, how many bought. */
function Tally({ label, tally, days }: { label: string; tally: NudgeTally; days: number }) {
  return (
    <Badge tone="outline">
      {label}: {count(tally.chosen)}
      {tally.measured > 0 ? ` · اشترى ${pct(tally.bought / tally.measured)} خلال ${count(days)} أيام` : ""}
    </Badge>
  );
}
