import { Unavailable, ApiError } from "daftar-admin-console";

export const Unreachable = () => <Unavailable feature="vouchers" error={new ApiError(0, "network", "تعذّر الاتصال")} onRetry={() => {}} />;

export const FeatureOff = () => <Unavailable feature="gateway" error={new ApiError(503, "disabled", "disabled")} />;

export const ServerError = () => (
  <Unavailable feature="customers" error={new ApiError(500, "internal", "خطأ داخلي في الخادم")} onRetry={() => {}} />
);
