import { useState } from "react";
import { Segmented } from "daftar-admin-console";

export const Period = () => {
  const [v, setV] = useState<"day" | "week" | "month">("week");
  return (
    <Segmented
      value={v}
      onChange={setV}
      options={[
        { id: "day", label: "اليوم" },
        { id: "week", label: "الأسبوع" },
        { id: "month", label: "الشهر" },
      ]}
    />
  );
};
