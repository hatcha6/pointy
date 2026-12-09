import { Skeleton } from "daftar-admin-console";

export const Lines = () => (
  <div className="stack" style={{ gap: 10, maxWidth: 420 }}>
    <Skeleton height={20} width="40%" />
    <Skeleton />
    <Skeleton width="80%" />
    <Skeleton height={80} />
  </div>
);
