import { Link } from "../../lib/router";
import { isPersona, personaInfo, personaWhy, type Persona } from "../../lib/personas";
import { Badge } from "../ui";

/**
 * A customer's personas as badges, each linking to everyone who holds it.
 * Keys alone (a list row) say what the persona means on hover; full personas
 * (a customer's page) say why this customer holds it. max shows the first
 * few and counts the rest.
 */
export function PersonaBadges({
  personas,
  max,
  brandName,
}: {
  personas: (string | Persona)[] | undefined;
  max?: number;
  brandName?: (key: string) => string;
}) {
  const known = (personas ?? []).filter((p) => isPersona(typeof p === "string" ? p : p.key));
  if (known.length === 0) return <span className="muted">—</span>;
  const shown = max ? known.slice(0, max) : known;
  return (
    <span className="row" style={{ gap: 4, flexWrap: "wrap" }}>
      {shown.map((p) => {
        const key = typeof p === "string" ? p : p.key;
        if (!isPersona(key)) return null;
        const info = personaInfo[key];
        const title = typeof p === "string" ? info.about : personaWhy(p, brandName);
        return (
          <Link key={key} to={`/cards/customers?persona=${key}`} title={title} onClick={(e) => e.stopPropagation()}>
            <Badge tone={info.tone}>{info.label}</Badge>
          </Link>
        );
      })}
      {known.length > shown.length && <bdi className="muted">+{(known.length - shown.length).toLocaleString("ar-LY")}</bdi>}
    </span>
  );
}
