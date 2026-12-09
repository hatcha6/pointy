import { useState } from "react";
import { Check, ClipboardList, Lightbulb } from "lucide-react";
import { Link } from "../../lib/router";
import { count, date } from "../../lib/format";
import { Badge, Button, Card, Empty, TimeAgo, Tabs } from "../../components/ui";
import { DataTable, Stacked, type Column } from "../../components/DataTable";
import { Dialog } from "../../components/dialog";
import { useAction } from "../../components/guarded";
import { Unavailable } from "../../components/Unavailable";
import { Phone } from "../../components/cards/Phone";
import { pct, segmentLabel } from "../../lib/segments";
import { counted, nouns } from "../../lib/personas";
import { queueInfo, queueOrder, useQueues, type QueueKey, type QueueRow } from "../../lib/engagement";

/**
 * Customers a persona puts in front of the operator, for a person to handle
 * (never an automatic push): those a refund burned, possible resellers, and
 * those who leave orders unpaid, beside the payment errors that say why.
 */
export function FollowUps() {
  const answer = useQueues();
  const [tab, setTab] = useState<QueueKey>("burned");
  const [marking, setMarking] = useState<QueueRow | null>(null);
  const [note, setNote] = useState("");
  const mark = useAction({ invalidate: [["cards", "queues"]], success: "عُلّم أنه تمت متابعته" });
  const queues = answer.data?.queues;
  const queue = queues?.[tab];
  const info = queueInfo[tab];

  async function submit() {
    if (!marking) return;
    const done = await mark.run("POST", `/v1/customers/admin/queues/${tab}/${encodeURIComponent(marking.customer_id)}`, { note: note.trim() });
    if (done) {
      setMarking(null);
      setNote("");
    }
  }

  const columns: Column<QueueRow>[] = [
    {
      key: "who",
      header: "الزبون",
      mobile: "title",
      cell: (r) => (
        <Stacked
          title={
            <Link to={`/cards/customers/${r.customer_id}`}>
              <Phone value={r.phone} />
            </Link>
          }
          sub={r.segment ? segmentLabel(r.segment) : undefined}
        />
      ),
    },
    { key: "why", header: "لماذا", mobile: "subtitle", cell: (r) => <span className="muted">{why(tab, r)}</span> },
    { key: "orders", header: "طلبات مُسلّمة", align: "end", wideOnly: true, cell: (r) => count(r.orders) },
    { key: "last", header: "آخر طلب", wideOnly: true, cell: (r) => (r.last_order_at ? <TimeAgo value={r.last_order_at} /> : <span className="faint">—</span>) },
    {
      key: "handled",
      header: "آخر متابعة",
      wideOnly: true,
      cell: (r) =>
        r.last_handled ? (
          <span className="muted" title={r.last_handled.note}>
            {date(r.last_handled.handled_at)} · {r.last_handled.actor || "—"}
          </span>
        ) : (
          <span className="faint">—</span>
        ),
    },
    {
      key: "act",
      header: "",
      mobile: "trailing",
      cell: (r) => (
        <Button size="sm" icon={<Check />} onClick={() => setMarking(r)}>
          تمت متابعته
        </Button>
      ),
    },
  ];

  return (
    <>
      <div className="page-head">
        <div className="titles">
          <h1>متابعة الزبائن</h1>
          <p>زبائن يستحقون كلمة من شخص لا إشعاراً آلياً. علّم كلاً منهم حين تتابعه فيخرج من القائمة.</p>
        </div>
      </div>

      {answer.isError ? (
        <Card>
          <Unavailable feature="customers" error={answer.error} onRetry={() => void answer.refetch()} />
        </Card>
      ) : (
        <div className="stack">
          <Tabs<QueueKey>
            value={tab}
            onChange={setTab}
            tabs={queueOrder.map((key) => ({
              id: key,
              label: queueInfo[key].label,
              badge: queues?.[key].total ? <Badge tone={key === "burned" ? "danger" : "warning"}>{count(queues[key].total)}</Badge> : undefined,
            }))}
          />
          <Card tight title={info.label} hint={queue ? `تمت متابعة ${count(queue.handled)}` : undefined}>
            <div className="muted" style={{ padding: "0 16px 12px" }}>
              <p>{info.about}</p>
              <p>
                <Lightbulb width={12} /> {info.act} {info.done}
              </p>
            </div>
            <DataTable
              rows={queue?.customers ?? []}
              columns={columns}
              rowKey={(r) => r.customer_id}
              loading={answer.isLoading}
              empty={<Empty icon={<ClipboardList />} title="لا أحد ينتظر متابعة هنا" />}
            />
            {queue && queue.total > queue.customers.length && (
              <p className="muted" style={{ padding: 12 }}>
                يظهر أول {count(queue.customers.length)} من {count(queue.total)}.
              </p>
            )}
          </Card>
        </div>
      )}

      <Dialog
        open={!!marking}
        onClose={() => setMarking(null)}
        busy={mark.busy}
        icon={<Check />}
        title="تمت متابعته؟"
        footer={
          <>
            <Button variant="primary" size="lg" onClick={() => void submit()} loading={mark.busy}>
              تمت المتابعة
            </Button>
            <Button size="lg" onClick={() => setMarking(null)} disabled={mark.busy}>
              تراجع
            </Button>
          </>
        }
      >
        <p>{info.done}</p>
        <textarea className="input" rows={3} maxLength={500} placeholder="ماذا فعلت؟ (اختياري)" value={note} onChange={(e) => setNote(e.target.value)} />
        {mark.error && <p className="error-text">{mark.error}</p>}
      </Dialog>
    </>
  );
}

/** Why a customer is in a queue, in their own numbers. */
function why(queue: QueueKey, r: QueueRow): string {
  switch (queue) {
    case "burned":
      return `رُدّ ثمن ${counted(r.refunds, nouns.orderOf)}${r.last_refund_at ? `، آخرها ${date(r.last_refund_at)}` : ""}`;
    case "resellers":
      return `أرسل إلى ${counted(r.recipients_30, nouns.account)} خلال 30 يوماً`;
    case "hesitant": {
      const parts = [r.unpaid ? `${pct(r.unpaid.raw)} من طلباته لم تُدفع` : ""];
      const latest = r.payment_errors?.[0];
      if (latest) parts.push(`آخر خطأ: «${latest.error}»`);
      return parts.filter(Boolean).join(" · ");
    }
  }
}
