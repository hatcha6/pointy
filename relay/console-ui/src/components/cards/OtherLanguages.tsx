import { Field } from "../ui";

/** The app's languages besides Arabic, as the relay names them. */
export const otherLanguages = [
  { id: "en", label: "الإنجليزية" },
  { id: "fr", label: "الفرنسية" },
] as const;

export type OtherLanguage = (typeof otherLanguages)[number]["id"];

/** Words written for one language: field → text. */
export type LanguageWords = Record<string, string>;

export type OtherLanguageTexts = Partial<Record<OtherLanguage, LanguageWords>>;

export type LanguageField = { key: string; label: string; long?: boolean; max: number; required?: boolean };

/** texts without blanks, or undefined when nothing is written. */
export function writtenTexts(texts: OtherLanguageTexts | undefined): OtherLanguageTexts | undefined {
  const out: OtherLanguageTexts = {};
  for (const { id } of otherLanguages) {
    const words = Object.fromEntries(Object.entries(texts?.[id] ?? {}).map(([k, v]) => [k, v.trim()]).filter(([, v]) => v));
    if (Object.keys(words).length) out[id] = words;
  }
  return Object.keys(out).length ? out : undefined;
}

/** A language with some of its required fields and not the others. */
export function halfWritten(texts: OtherLanguageTexts | undefined, fields: LanguageField[]): OtherLanguage | undefined {
  const required = fields.filter((f) => f.required).map((f) => f.key);
  for (const { id } of otherLanguages) {
    const filled = required.filter((key) => texts?.[id]?.[key]?.trim());
    if (filled.length && filled.length < required.length) return id;
  }
  return undefined;
}

/**
 * The same words for customers whose app is in English or French, written by
 * the operator (nothing is translated by machine). A language left blank is
 * sent the Arabic; French falls back to the English first where the relay
 * says so. Apps from before the language setting always get the Arabic.
 */
export function OtherLanguages({
  texts,
  onChange,
  fields,
  hint,
  open,
}: {
  texts: OtherLanguageTexts | undefined;
  onChange: (next: OtherLanguageTexts) => void;
  fields: LanguageField[];
  hint: string;
  /** Shown open, for a dialog that holds nothing else. */
  open?: boolean;
}) {
  const half = halfWritten(texts, fields);
  const written = otherLanguages.filter(({ id }) => Object.values(texts?.[id] ?? {}).some((v) => v.trim())).length;
  const set = (lang: OtherLanguage, key: string, value: string) =>
    onChange({ ...texts, [lang]: { ...(texts?.[lang] ?? {}), [key]: value } });
  return (
    <details className="edit-more" open={open || written > 0 || undefined}>
      <summary>بلغات التطبيق الأخرى{written ? ` · ${written === 2 ? "لغتان" : "لغة واحدة"}` : " (اختياري)"}</summary>
      <div className="form">
        <p className="muted small">{hint}</p>
        {otherLanguages.map(({ id, label }) => (
          <fieldset key={id} className="language-words">
            <legend>{label}</legend>
            {fields.map((field) => {
              const value = texts?.[id]?.[field.key] ?? "";
              const inputId = `words-${id}-${field.key}`;
              return (
                <Field key={field.key} label={field.label} htmlFor={inputId}>
                  {field.long ? (
                    <textarea id={inputId} className="input" dir="ltr" lang={id} rows={2} maxLength={field.max} value={value} onChange={(e) => set(id, field.key, e.target.value)} />
                  ) : (
                    <input id={inputId} className="input" dir="ltr" lang={id} maxLength={field.max} value={value} onChange={(e) => set(id, field.key, e.target.value)} />
                  )}
                </Field>
              );
            })}
          </fieldset>
        ))}
        {half && <p className="language-words-error">اكتب {fields.filter((f) => f.required).map((f) => f.label).join(" و")} معاً بـ{otherLanguages.find((l) => l.id === half)?.label}، أو اترك الاثنين فارغين.</p>}
      </div>
    </details>
  );
}
