import { useState } from "react";
import { Pager } from "daftar-admin-console";

export const MiddlePage = () => {
  const [page, setPage] = useState(2);
  const total = 1234, size = 50;
  const start = page * size, end = Math.min(total, start + size);
  return <Pager page={page} last={Math.ceil(total / size) - 1} start={start} end={end} total={total} onPage={setPage} unit="طلب" />;
};

export const FirstPage = () => <Pager page={0} last={3} start={0} end={50} total={180} onPage={() => {}} unit="متجر" />;
