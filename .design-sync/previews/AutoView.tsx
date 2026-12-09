import { AutoView } from "daftar-admin-console";

export const SupplierAnswer = () => (
  <AutoView
    data={{
      status: "ok",
      result: {
        products: [
          { sku: "LBY-10", name: "Libyana 10", price: 9.6, available: true },
          { sku: "LBY-20", name: "Libyana 20", price: 19.2, available: true },
          { sku: "MDR-5", name: "Almadar 5", price: 4.85, available: false },
        ],
      },
    }}
  />
);

export const RawJson = () => <AutoView data={{ balance: "1240.50", currency: "USD", account: "daftar-main" }} />;

export const NoResults = () => <AutoView data={[]} />;
