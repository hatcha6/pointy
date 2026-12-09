import { useState } from "react";
import { Combobox, Field } from "daftar-admin-console";

const shops = [
  { value: "s-104", label: "متجر النور للاتصالات", sub: "طرابلس", group: "الغرب" },
  { value: "s-117", label: "مكتبة الفجر", sub: "بنغازي", group: "الشرق" },
  { value: "s-121", label: "سوبرماركت الهدى", sub: "مصراتة", group: "الغرب" },
  { value: "s-130", label: "اتصالات الريم", sub: "الزاوية", group: "الغرب" },
];

export const Chosen = () => {
  const [v, setV] = useState("s-117");
  return (
    <div style={{ maxWidth: 360 }}>
      <Field label="المتجر">
        <Combobox value={v} onChange={setV} options={shops} ariaLabel="المتجر" />
      </Field>
    </div>
  );
};

export const EmptyInvalid = () => {
  const [v, setV] = useState("");
  return (
    <div style={{ maxWidth: 360 }}>
      <Field label="المتجر" error="اختر متجراً.">
        <Combobox value={v} onChange={setV} options={shops} placeholder="ابحث باسم المتجر…" invalid ariaLabel="المتجر" />
      </Field>
    </div>
  );
};
