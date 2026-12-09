import { Suspense, lazy, useEffect, useState } from "react";
import { useQueryClient } from "@tanstack/react-query";
import { onSignedOut } from "./lib/api";
import { setPageTitle } from "./lib/title";
import { keys, useMe } from "./lib/queries";
import { match, usePath, useRouter } from "./lib/router";
import { Shell } from "./components/Shell";
import { pageTitles } from "./components/nav";
import { Skeleton } from "./components/ui";
import { Login } from "./pages/Login";
import { Invite } from "./pages/Invite";
import { Home } from "./pages/Home";
import { Shops } from "./pages/Shops";
import { ShopDetail } from "./pages/ShopDetail";
import { TopUps } from "./pages/TopUps";
import { TopUpDetail } from "./pages/TopUpDetail";
import { Purchases } from "./pages/Purchases";
import { Finance } from "./pages/Finance";
import { Card, Empty } from "./components/ui";
import { Link } from "./lib/router";

// Pages most visits never open load on first use.
const Wallets = lazy(() => import("./pages/Wallets").then((m) => ({ default: m.Wallets })));
const Licenses = lazy(() => import("./pages/Licenses").then((m) => ({ default: m.Licenses })));
const Sms = lazy(() => import("./pages/Sms").then((m) => ({ default: m.Sms })));
const Catalog = lazy(() => import("./pages/vouchers/Catalog").then((m) => ({ default: m.Catalog })));
const CatalogEditor = lazy(() => import("./pages/vouchers/CatalogEditor").then((m) => ({ default: m.CatalogEditor })));
const Suppliers = lazy(() => import("./pages/vouchers/Suppliers").then((m) => ({ default: m.Suppliers })));
const Stock = lazy(() => import("./pages/vouchers/Stock").then((m) => ({ default: m.Stock })));
const Company = lazy(() => import("./pages/vouchers/Company").then((m) => ({ default: m.Company })));
const Pricing = lazy(() => import("./pages/vouchers/Pricing").then((m) => ({ default: m.Pricing })));
const Services = lazy(() => import("./pages/vouchers/Services").then((m) => ({ default: m.Services })));
const Margins = lazy(() => import("./pages/vouchers/Margins").then((m) => ({ default: m.Margins })));
const Fleet = lazy(() => import("./pages/Fleet").then((m) => ({ default: m.Fleet })));
const Operators = lazy(() => import("./pages/Operators").then((m) => ({ default: m.Operators })));
const ActivityLog = lazy(() => import("./pages/ActivityLog").then((m) => ({ default: m.ActivityLog })));
const Settings = lazy(() => import("./pages/Settings").then((m) => ({ default: m.Settings })));
const Moamalat = lazy(() => import("./pages/Moamalat").then((m) => ({ default: m.Moamalat })));
const System = lazy(() => import("./pages/System").then((m) => ({ default: m.System })));
const CardCustomers = lazy(() => import("./pages/cards/Customers").then((m) => ({ default: m.Customers })));
const CardCustomerDetail = lazy(() => import("./pages/cards/CustomerDetail").then((m) => ({ default: m.CustomerDetail })));
const CardOrders = lazy(() => import("./pages/cards/CustomerOrders").then((m) => ({ default: m.CustomerOrders })));
const CardReports = lazy(() => import("./pages/cards/Reports").then((m) => ({ default: m.Reports })));
const CardCampaigns = lazy(() => import("./pages/cards/Campaigns").then((m) => ({ default: m.Campaigns })));
const CardShelf = lazy(() => import("./pages/cards/Shelf").then((m) => ({ default: m.Shelf })));
const CardTranslations = lazy(() => import("./pages/cards/Translations").then((m) => ({ default: m.Translations })));
const CardBundles = lazy(() => import("./pages/cards/Bundles").then((m) => ({ default: m.Bundles })));
const CardEsimPromos = lazy(() => import("./pages/cards/EsimPromos").then((m) => ({ default: m.EsimPromos })));
const CardSegments = lazy(() => import("./pages/cards/Segments").then((m) => ({ default: m.Segments })));
const CardPersonas = lazy(() => import("./pages/cards/Personas").then((m) => ({ default: m.Personas })));
const CardFollowUps = lazy(() => import("./pages/cards/FollowUps").then((m) => ({ default: m.FollowUps })));
const CardNudges = lazy(() => import("./pages/cards/Nudges").then((m) => ({ default: m.Nudges })));
const CardOfferBuilder = lazy(() => import("./pages/cards/OfferBuilder").then((m) => ({ default: m.OfferBuilder })));
const CardOffers = lazy(() => import("./pages/cards/Offers").then((m) => ({ default: m.Offers })));
const CardNotifications = lazy(() => import("./pages/cards/Notifications").then((m) => ({ default: m.Notifications })));
const Ledger = lazy(() => import("./pages/Ledger").then((m) => ({ default: m.Ledger })));

/** An old address that moved: replaced, so Back does not bounce. */
function Redirect({ to }: { to: string }) {
  const { navigate } = useRouter();
  useEffect(() => navigate(to, { replace: true }), [to]);
  return null;
}

function Page({ path }: { path: string }) {
  const shop = match("/shops/:id", path);
  if (shop) return <ShopDetail key={shop.id} id={shop.id} />;
  const topUp = match("/topups/:id", path);
  if (topUp) return <TopUpDetail key={topUp.id} id={topUp.id} />;
  const cardCustomer = match("/cards/customers/:id", path);
  if (cardCustomer) return <CardCustomerDetail key={cardCustomer.id} id={cardCustomer.id} />;
  switch (path) {
    case "/":
      return <Home />;
    case "/shops":
      return <Shops />;
    case "/topups":
      return <TopUps />;
    case "/purchases":
      return <Purchases />;
    case "/finance":
      return <Finance />;
    case "/ledger":
      return <Ledger />;
    case "/activity":
      return <ActivityLog />;
    case "/operators":
      return <Operators />;
    case "/integrations":
      return <Redirect to="/settings?section=integrations" />;
    case "/settings":
      return <Settings />;
    case "/fleet":
      return <Fleet />;
    case "/system":
      return <System />;
    case "/alerts":
      return <Redirect to="/settings?section=alerts" />;
    case "/wallets":
      return <Wallets />;
    case "/licenses":
      return <Licenses />;
    case "/sms":
      return <Sms />;
    case "/moamalat":
      return <Moamalat />;
    case "/catalog":
      return <Catalog />;
    case "/catalog/edit":
      return <CatalogEditor />;
    case "/suppliers":
      return <Suppliers />;
    case "/stock":
      return <Stock />;
    case "/company":
      return <Company />;
    case "/pricing":
      return <Pricing />;
    case "/services":
      return <Services />;
    case "/margins":
      return <Margins />;
    case "/cards/customers":
      return <CardCustomers />;
    case "/cards/orders":
      return <CardOrders />;
    case "/cards/reports":
      return <CardReports />;
    case "/cards/notifications":
      return <CardNotifications />;
    case "/cards/shelf":
      return <CardShelf />;
    case "/cards/translations":
      return <CardTranslations />;
    case "/cards/esim-promos":
      return <CardEsimPromos />;
    case "/cards/bundles":
      return <CardBundles />;
    case "/cards/campaigns":
      return <CardCampaigns />;
    case "/cards/segments":
      return <CardSegments />;
    case "/cards/personas":
      return <CardPersonas />;
    case "/cards/follow-ups":
      return <CardFollowUps />;
    case "/cards/nudges":
      return <CardNudges />;
    case "/cards/offers":
      return <CardOffers />;
    case "/cards/offers/new":
      return <CardOfferBuilder />;
    default:
      return (
        <Card>
          <Empty title="الصفحة غير موجودة">
            <Link to="/">العودة إلى الرئيسية</Link>
          </Empty>
        </Card>
      );
  }
}

export function App() {
  const path = usePath();
  const me = useMe();
  const queryClient = useQueryClient();
  const [expired, setExpired] = useState(false);

  // Any request that finds the session gone drops back to the sign-in
  // screen at the same address, so signing in again resumes the same page.
  useEffect(
    () =>
      onSignedOut(() => {
        setExpired(true);
        queryClient.setQueryData(keys.me, null);
      }),
    [queryClient],
  );

  useEffect(() => {
    if (me.data) setExpired(false);
  }, [me.data]);

  useEffect(() => {
    const name = pageTitles[path] ?? (path === "/catalog/edit" ? "تعديل الكتالوج" : path === "/cards/offers/new" ? "عرض جديد" : path.startsWith("/shops/") ? "متجر" : path.startsWith("/topups/") ? "عملية شحن" : path.startsWith("/cards/customers/") ? "زبون" : "");
    setPageTitle(name ? `${name} — دفتر` : "دفتر — لوحة التشغيل");
  }, [path]);

  if (path === "/invite") return <Invite />;
  if (me.isLoading) {
    return (
      <div style={{ padding: 40 }}>
        <Skeleton height={24} width={200} />
      </div>
    );
  }
  if (!me.data) return <Login expired={expired} />;
  return (
    <Shell me={me.data}>
      <Suspense
        fallback={
          <div className="stack">
            <Skeleton height={28} width={220} />
            <Skeleton height={240} />
          </div>
        }
      >
        <Page path={path} />
      </Suspense>
    </Shell>
  );
}
