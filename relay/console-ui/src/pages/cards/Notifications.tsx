import { useState } from "react";
import { BellRing, Send } from "lucide-react";
import { cardAudience, cardKeys, useCardNotifications, useCardSummary } from "../../lib/cards";
import { useSearchParam } from "../../lib/router";
import { segmentInfo, segmentOrder, useSegments, type SegmentKey } from "../../lib/segments";
import { count } from "../../lib/format";
import { counted, isPersona, nouns, personaInfo, personaOrder, useTraits, type PersonaKey } from "../../lib/personas";
import { useAudienceCount } from "../../lib/engagement";
import { Button, Card, Notice, Segmented, Switch } from "../../components/ui";
import { Dialog } from "../../components/dialog";
import { useAction } from "../../components/guarded";
import { Unavailable } from "../../components/Unavailable";
import { NotificationForm, emptyNotification, notificationBody, notificationReady, type NotificationDraft } from "../../components/cards/NotificationForm";
import { NotificationsTable } from "./CustomerDetail";

type Audience = "all" | "ios" | "play" | "apk" | "segments";

const audienceHint: Record<Audience, string> = {
  all: "كل جهاز ثبّت التطبيق ووافق على الإشعارات، دخل بحسابه أم لا.",
  ios: "تطبيق الآيفون يبيع خدمات الاتصالات والإنترنت فقط: لا تعلن فيه عن الألعاب وبطاقات الهدايا.",
  play: "أندرويد المثبّت من جوجل بلاي. يبيع خدمات الاتصالات والإنترنت فقط: لا تعلن فيه عن الألعاب وبطاقات الهدايا.",
  apk: "أندرويد المثبّت من موقعنا.",
  segments: "من تصلهم الإشعارات، على أي تطبيق، في الشرائح المختارة ولهم أحد أنماط السلوك المختارة (اختر من أحدهما أو كليهما).",
};

/** Notifications to the app's users: compose, send, and what was sent. */
export function Notifications() {
  const summary = useCardSummary();
  const log = useCardNotifications({ limit: "200" });
  const [draft, setDraft] = useState<NotificationDraft>(emptyNotification);
  // Opened from the segments page: those segments, chosen.
  const [segmentsParam] = useSearchParam("segments");
  const [chosen, setChosen] = useState<SegmentKey[]>(() =>
    segmentsParam.split(",").filter((k): k is SegmentKey => k in segmentInfo),
  );
  // …or from the behavior page: those personas.
  const [personasParam] = useSearchParam("personas");
  const [personas, setPersonas] = useState<PersonaKey[]>(() => personasParam.split(",").filter(isPersona));
  const [audience, setAudience] = useState<Audience>(chosen.length || personas.length ? "segments" : "all");
  const [atTheirHour, setAtTheirHour] = useState(false);
  const segments = useSegments();
  const traits = useTraits();
  const audienceCount = useAudienceCount(chosen, personas, [], audience === "segments");
  const reach = chosen.length + personas.length ? (audienceCount.data?.kept ?? 0) : 0;
  const capped = audienceCount.data?.capped ?? 0;
  const toggle = (key: SegmentKey) => setChosen((c) => (c.includes(key) ? c.filter((k) => k !== key) : [...c, key]));
  const togglePersona = (key: PersonaKey) => setPersonas((c) => (c.includes(key) ? c.filter((k) => k !== key) : [...c, key]));
  const audienceName = audience === "segments" ? counted(reach, nouns.customer) : cardAudience[audience];
  const [confirming, setConfirming] = useState(false);
  const send = useAction({ invalidate: [cardKeys.all], success: "أُرسل الإشعار" });
  const configured = log.data?.push_configured ?? summary.data?.push_configured;
  const ready = notificationReady(draft) && (audience !== "segments" || reach > 0);

  async function submit() {
    const result = await send.run("POST", "/v1/customers/admin/notifications", {
      ...notificationBody(draft),
      audience,
      ...(audience === "segments" ? { segments: chosen, personas, at_their_hour: atTheirHour } : {}),
    });
    setConfirming(false);
    if (result) setDraft(emptyNotification);
  }

  return (
    <>
      <div className="page-head">
        <div className="titles">
          <h1>إشعارات دفتر كروت</h1>
          <p>رسالة تظهر على هواتف مستخدمي التطبيق. لزبون واحد، افتح ملفه من صفحة الزبائن.</p>
        </div>
      </div>

      {configured === false && (
        <div style={{ marginBottom: 16 }}>
        <Notice tone="warning" icon={<BellRing />}>
          الإرسال غير مفعّل على الخادم: أضف مفتاح حساب الخدمة من Firebase في <span className="mono">POINTY_RELAY_FCM_SERVICE_ACCOUNT</span> ثم أعد تشغيله.
        </Notice>
        </div>
      )}

      <Card title="إشعار جديد">
        <div className="form" style={{ marginBottom: 16 }}>
          <Segmented<Audience>
            value={audience}
            onChange={setAudience}
            options={[
              { id: "all", label: "الجميع" },
              { id: "ios", label: "آيفون" },
              { id: "play", label: "بلاي" },
              { id: "apk", label: "أندرويد (الموقع)" },
              { id: "segments", label: "شرائح وسلوك" },
            ]}
          />
          {audience === "segments" && (
            <>
              <div className="muted small">الشرائح</div>
              <div className="chips">
                {segmentOrder.map((key) => {
                  const s = segments.data?.segments.find((x) => x.key === key);
                  return (
                    <button key={key} type="button" className={`chip ${chosen.includes(key) ? "on" : ""}`} onClick={() => toggle(key)} disabled={!s?.reachable}>
                      {segmentInfo[key].label} · {count(s?.reachable ?? 0)}
                    </button>
                  );
                })}
              </div>
              <div className="muted small">السلوك</div>
              <div className="chips">
                {personaOrder.map((key) => {
                  const p = traits.data?.personas.find((x) => x.key === key);
                  return (
                    <button key={key} type="button" className={`chip ${personas.includes(key) ? "on" : ""}`} onClick={() => togglePersona(key)} disabled={!p?.reachable && !personas.includes(key)}>
                      {personaInfo[key].label} · {count(p?.reachable ?? 0)}
                    </button>
                  );
                })}
              </div>
              <label className="row" style={{ gap: 8 }}>
                <Switch on={atTheirHour} onChange={setAtTheirHour} label="في ساعة كل زبون" />
                <span>
                  في ساعة كل زبون <span className="muted">— يصل كلاً منهم في الوقت الذي يشتري فيه عادة، خلال 24 ساعة</span>
                </span>
              </label>
              {capped > 0 && (
                <p className="muted">
                  لن يصل {count(capped)} منهم: بلغوا حد إشعارات التسويق هذا الأسبوع ({count(audienceCount.data?.cap ?? 0)} لكل زبون).
                </p>
              )}
            </>
          )}
          <p className="muted">
            {audienceHint[audience]}
            {audience === "all" && summary.data ? ` (${count(summary.data.stats.with_push)} زبوناً مسجّلاً يستقبلها، وغيرهم ممن لم يدخل.)` : ""}
          </p>
        </div>
        <NotificationForm draft={draft} onChange={setDraft} />
        <div className="row" style={{ marginTop: 16 }}>
          <Button variant="primary" size="lg" icon={<Send />} disabled={!ready || configured === false} onClick={() => setConfirming(true)}>
            إرسال إلى {audienceName}
          </Button>
        </div>
      </Card>

      <Card tight title="ما أُرسل" className="gap-top">
        {log.isError ? (
          <Unavailable feature="customers" error={log.error} onRetry={() => void log.refetch()} />
        ) : (
          <NotificationsTable notifications={log.data?.notifications ?? []} showAudience />
        )}
      </Card>

      <Dialog
        open={confirming}
        onClose={() => setConfirming(false)}
        busy={send.busy}
        icon={<Send />}
        title={`إرسال إلى ${audienceName}؟`}
        footer={
          <>
            <Button variant="primary" size="lg" onClick={() => void submit()} loading={send.busy}>
              إرسال الآن
            </Button>
            <Button size="lg" onClick={() => setConfirming(false)} disabled={send.busy}>
              تراجع
            </Button>
          </>
        }
      >
        <p>
          {audience === "segments" && atTheirHour
            ? `«${draft.title}» يصل كل زبون في ساعته خلال 24 ساعة، ولا يمكن سحبه بعد الإرسال.`
            : `«${draft.title}» يصل خلال ثوانٍ ولا يمكن سحبه بعد الإرسال.`}
        </p>
        {send.error && <p className="error-text">{send.error}</p>}
      </Dialog>
    </>
  );
}
