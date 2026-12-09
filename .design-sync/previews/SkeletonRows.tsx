import { SkeletonRows } from "daftar-admin-console";

export const InTable = () => (
  <div className="table-wrap" style={{ maxWidth: 640 }}>
    <table className="table">
      <thead>
        <tr><th>المتجر</th><th>المدينة</th><th>الحالة</th><th>الرصيد</th></tr>
      </thead>
      <SkeletonRows rows={4} cols={4} />
    </table>
  </div>
);
