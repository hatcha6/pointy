import { useEffect, useMemo, useState } from "react";
import { Languages, Save, Search, Trash2 } from "lucide-react";
import { cardKeys, useCatalogTranslations, type CatalogSource, type CatalogTranslation } from "../../lib/cards";
import { Badge, Button, Card, Empty, Segmented, SkeletonRows } from "../../components/ui";
import { useAction } from "../../components/guarded";
import { ApiError } from "../../lib/api";
import { Unavailable } from "../../components/Unavailable";

// «ترجمة الكتالوج»: the app's catalog in English and French, written by hand.
// Arabic stays the source; a translation written from Arabic that has since
// changed is set aside (the app shows the Arabic) until it is written again.

type Lang = "en" | "fr";
type Status = "todo" | "stale" | "auto" | "all";
type Kind = "all" | CatalogSource["kind"];

const langs: { id: Lang; label: string }[] = [
  { id: "en", label: "الإنجليزية" },
  { id: "fr", label: "الفرنسية" },
];

const kinds: { id: Kind; label: string }[] = [
  { id: "all", label: "الكل" },
  { id: "brand", label: "البطاقات" },
  { id: "item", label: "الفئات" },
  { id: "category", label: "الأقسام" },
  { id: "country", label: "الدول" },
  { id: "target", label: "خانات الحساب" },
  { id: "bundle", label: "الباقات" },
];

const fields: Record<string, string> = {
  "category.name": "اسم القسم",
  "country.name": "اسم الدولة",
  "brand.name": "اسم البطاقة",
  "brand.badge": "الشارة",
  "brand.redeem_hint": "طريقة الاستخدام",
  "target.hint": "أين يجد الزبون معرّفه",
  "target.label": "اسم الخانة",
  "target.option": "خيار في الخانة",
  "item.label": "اسم الفئة",
  "item.promo": "شارة العرض",
  "bundle.name": "اسم الباقة",
  "bundle.tagline": "وصف الباقة",
};

/** How many rows show before «عرض المزيد»: a phone stays light. */
const pageSize = 60;

export function Translations() {
  const query = useCatalogTranslations();
  const [lang, setLang] = useState<Lang>("en");
  const [status, setStatus] = useState<Status>("todo");
  const [kind, setKind] = useState<Kind>("all");
  const [text, setText] = useState("");
  const [shown, setShown] = useState(pageSize);
  // Typed and not yet saved, by language then string id.
  const [drafts, setDrafts] = useState<Record<string, string>>({});
  const save = useAction<unknown>({ invalidate: [cardKeys.translations], success: "حُفظت الترجمة" });
  const clean = useAction<unknown>({ invalidate: [cardKeys.translations], success: "حُذفت الترجمات الزائدة" });
  // Strings whose Arabic changed while they were being typed (a 409): marked
  // until saved, so the operator checks each against the new Arabic.
  const [changed, setChanged] = useState<Set<string>>(new Set());

  const saved = useMemo(() => {
    const rows = new Map<string, CatalogTranslation>();
    for (const row of query.data?.translations ?? []) {
      if (row.lang === lang) rows.set(row.id, row);
    }
    return rows;
  }, [query.data, lang]);

  const sources = query.data?.sources ?? [];
  // Written by an operator (and current), or said by the relay itself
  // (country names, «10 دولار»): neither needs typing.
  const written = (id: string) => {
    const row = saved.get(id);
    return !!row && !row.stale;
  };
  const automatic = (source: CatalogSource) => !saved.has(source.id) && !!source.defaults?.[lang];
  const done = sources.filter((s) => written(s.id)).length;
  const autoCount = sources.filter(automatic).length;
  const staleCount = sources.filter((s) => saved.get(s.id)?.stale).length;
  const todoCount = sources.length - done - autoCount;
  // Rows for strings no longer in the catalog: never served, only clutter.
  const orphans = (query.data?.translations ?? []).filter((row) => row.orphan && row.lang === lang);

  const needle = text.trim().toLowerCase();
  const listed = sources.filter((source) => {
    if (kind !== "all" && source.kind !== kind) return false;
    const row = saved.get(source.id);
    if (status === "todo" && (written(source.id) || automatic(source))) return false;
    if (status === "stale" && !row?.stale) return false;
    if (status === "auto" && !automatic(source)) return false;
    if (!needle) return true;
    return [source.arabic, source.context ?? "", source.id, row?.text ?? "", source.defaults?.[lang] ?? ""].some((v) =>
      v.toLowerCase().includes(needle),
    );
  });

  const draftKey = (id: string) => `${lang}\u0000${id}`;
  const pending = Object.keys(drafts).filter((key) => key.startsWith(`${lang}\u0000`));
  const unsaved = Object.keys(drafts).length > 0;

  // Typed work is not lost to a closed tab without a word.
  useEffect(() => {
    if (!unsaved) return;
    const warn = (event: BeforeUnloadEvent) => {
      event.preventDefault();
      event.returnValue = "";
    };
    window.addEventListener("beforeunload", warn);
    return () => window.removeEventListener("beforeunload", warn);
  }, [unsaved]);

  async function submit() {
    const hashes = new Map(sources.map((s) => [s.id, s.hash]));
    const entries = pending.map((key) => {
      const id = key.slice(lang.length + 1);
      return { id, lang, text: drafts[key], hash: hashes.get(id) ?? "" };
    });
    const result = await save.run("PUT", "/v1/customers/admin/translations", { entries });
    if (result) {
      setDrafts((all) => Object.fromEntries(Object.entries(all).filter(([key]) => !pending.includes(key))));
      setChanged(new Set());
    }
  }

  // A 409 names the strings whose Arabic moved: read the new Arabic, keep what
  // was typed, and mark them for a second look.
  const refetch = query.refetch;
  useEffect(() => {
    if (!save.lastError || !(save.lastError instanceof ApiError) || save.lastError.code !== "source_changed") return;
    const ids = save.lastError.details.ids;
    if (Array.isArray(ids)) setChanged(new Set(ids.map(String)));
    void refetch();
  }, [save.lastError, refetch]);

  async function removeOrphans() {
    await clean.run("PUT", "/v1/customers/admin/translations", {
      entries: orphans.map((row) => ({ id: row.id, lang: row.lang, text: "" })),
    });
  }

  return (
    <>
      <div className="page-head">
        <div className="titles">
          <h1>ترجمة الكتالوج</h1>
          <p>
            ما يراه من يختار الإنجليزية أو الفرنسية في تطبيق دفتر كروت. العربية هي الأصل: ما لم يُترجم يظهر بالعربية، وإذا تغيّر
            النص العربي بعد ترجمته تُعلَّم الترجمة «قديمة» ويعود التطبيق للعربية حتى تُكتب من جديد. أسماء الدول وفئات مثل «10 دولار»
            يترجمها النظام وحده، ويمكن كتابة غيرها. النسخ القديمة من التطبيق لا تتأثر.
          </p>
        </div>
      </div>

      {query.isError ? (
        <Card>
          <Unavailable feature="customers" error={query.error} onRetry={() => void query.refetch()} />
        </Card>
      ) : (
        <Card tight>
          <div className="toolbar stacks">
            <Segmented<Lang> value={lang} onChange={setLang} options={langs} />
            <Segmented<Status>
              value={status}
              onChange={(v) => {
                setStatus(v);
                setShown(pageSize);
              }}
              options={[
                { id: "todo", label: `تحتاج ترجمة (${todoCount.toLocaleString("ar")})` },
                { id: "stale", label: `قديمة (${staleCount.toLocaleString("ar")})` },
                { id: "auto", label: `تلقائية (${autoCount.toLocaleString("ar")})` },
                { id: "all", label: "الكل" },
              ]}
            />
            <div className="search-input">
              <Search />
              <input
                className="input"
                placeholder="ابحث بالعربية أو بالترجمة"
                value={text}
                onChange={(e) => {
                  setText(e.target.value);
                  setShown(pageSize);
                }}
              />
            </div>
          </div>
          <div className="translation-kinds">
            {kinds.map((k) => (
              <button key={k.id} type="button" className={`chip${kind === k.id ? " on" : ""}`} onClick={() => setKind(k.id)}>
                {k.label}
              </button>
            ))}
          </div>
          {query.data && (
            <div className="translation-progress">
              <div className="translation-bar" aria-hidden>
                <span style={{ width: `${sources.length ? (100 * done) / sources.length : 0}%` }} />
                <span className="auto" style={{ width: `${sources.length ? (100 * autoCount) / sources.length : 0}%` }} />
              </div>
              <span className="muted">
                مكتوبة {done.toLocaleString("ar")} · تلقائية {autoCount.toLocaleString("ar")} · بقي {todoCount.toLocaleString("ar")} من{" "}
                {sources.length.toLocaleString("ar")}
              </span>
            </div>
          )}
          {orphans.length > 0 && query.data?.editable && (
            <div className="translation-orphans">
              <span>
                {orphans.length.toLocaleString("ar")} ترجمة لنصوص لم تعد في الكتالوج (بطاقة أو فئة حُذفت). لا تظهر لأحد.
              </span>
              <Button size="sm" icon={<Trash2 />} loading={clean.busy} onClick={() => void removeOrphans()}>
                حذفها
              </Button>
            </div>
          )}

          {query.isLoading ? (
            <SkeletonRows rows={6} cols={2} />
          ) : listed.length === 0 ? (
            <Empty icon={<Languages />} title={status === "todo" ? "كل شيء مترجم هنا" : "لا شيء هنا"} />
          ) : (
            <ul className="translation-list">
              {listed.slice(0, shown).map((source) => {
                const row = saved.get(source.id);
                const key = draftKey(source.id);
                const value = drafts[key] ?? row?.text ?? "";
                const fallback = source.defaults?.[lang];
                return (
                  <li key={source.id} className="translation-row">
                    <div className="translation-meta">
                      <span>{fields[`${source.kind}.${source.field}`] ?? source.field}</span>
                      {source.context && source.context !== source.arabic && <span className="muted">· {source.context}</span>}
                      {row?.stale && <Badge tone="warning">قديمة</Badge>}
                      {changed.has(source.id) && <Badge tone="warning">تغيّر العربي أثناء الكتابة</Badge>}
                      {!row && fallback && <Badge tone="neutral">تلقائية</Badge>}
                      {drafts[key] !== undefined && <Badge tone="info">لم تُحفظ</Badge>}
                    </div>
                    <div className="translation-arabic">{source.arabic}</div>
                    {row?.stale && (
                      <div className="translation-old-row">
                        <span className="muted translation-old" dir="ltr">
                          {row.text}
                        </span>
                        {drafts[key] === undefined && query.data?.editable && (
                          <Button size="sm" onClick={() => setDrafts((all) => ({ ...all, [key]: row.text }))}>
                            ما زالت صحيحة
                          </Button>
                        )}
                      </div>
                    )}
                    <textarea
                      className="input"
                      dir="ltr"
                      rows={source.field === "redeem_hint" || source.field === "hint" ? 3 : 1}
                      maxLength={600}
                      disabled={!query.data?.editable}
                      placeholder={fallback ?? (lang === "en" ? "English" : "Français")}
                      value={value}
                      onChange={(e) => {
                        const next = e.target.value;
                        setDrafts((all) => {
                          const copy = { ...all };
                          if (next === (row?.text ?? "") && !row?.stale) delete copy[key];
                          else copy[key] = next;
                          return copy;
                        });
                      }}
                    />
                  </li>
                );
              })}
            </ul>
          )}
          {listed.length > shown && (
            <div className="row" style={{ justifyContent: "center", padding: 12 }}>
              <Button onClick={() => setShown((n) => n + pageSize)}>عرض المزيد ({(listed.length - shown).toLocaleString("ar")})</Button>
            </div>
          )}
          {pending.length > 0 && (
            <div className="translation-save">
              <Button variant="primary" size="lg" icon={<Save />} loading={save.busy} onClick={() => void submit()}>
                حفظ {pending.length.toLocaleString("ar")}
              </Button>
              <Button size="lg" disabled={save.busy} onClick={() => setDrafts((all) => Object.fromEntries(Object.entries(all).filter(([k]) => !pending.includes(k))))}>
                تراجع
              </Button>
              {save.error && <span className="error-text">{save.error}</span>}
            </div>
          )}
        </Card>
      )}
    </>
  );
}
