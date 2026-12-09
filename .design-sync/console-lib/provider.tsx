import { useLayoutEffect, useState, type ReactNode } from "react";
import { QueryClient, QueryClientProvider, type QueryKey } from "@tanstack/react-query";
import { RouterProvider } from "../../relay/console-ui/src/lib/router";
import { ToastProvider } from "../../relay/console-ui/src/components/toast";

/**
 * Everything a console screen expects around it: a query cache, the router
 * and the toast host, in a right-to-left Arabic container. Wrap any console
 * component in it. `seed` pre-fills the query cache so data-bound cards
 * render real-looking content without a relay: each entry is a query key the
 * component reads and the data it would have received; seeded data is never
 * refetched. An unseeded query calls the relay API as in the console, and
 * without one shows the component's own error state.
 *
 * The console's theme and direction live on the document root
 * (`<html dir="rtl" data-theme>`), as in the console's index.html, so dialogs
 * and toasts portalled to <body> get them too; the provider sets both.
 */
export function ConsoleProvider({
  children,
  seed,
  theme,
}: {
  children: ReactNode;
  /** Query key and data pairs to pre-fill, e.g. `[[["wallet","config"], {...}]]`. */
  seed?: Array<[QueryKey, unknown]>;
  /** Force a colour theme on the document root; by default the system preference decides. */
  theme?: "light" | "dark";
}) {
  const [client] = useState(() => {
    const qc = new QueryClient({
      defaultOptions: {
        queries: { retry: false, staleTime: Infinity, refetchOnWindowFocus: false, queryFn: () => new Promise(() => {}) },
      },
    });
    for (const [key, data] of seed ?? []) qc.setQueryData(key, data);
    return qc;
  });
  useLayoutEffect(() => {
    const root = document.documentElement;
    root.dir = "rtl";
    root.lang = "ar";
    if (theme) root.dataset.theme = theme;
    else delete root.dataset.theme;
  }, [theme]);
  return (
    <QueryClientProvider client={client}>
      <RouterProvider>
        <ToastProvider>
          <div dir="rtl" lang="ar" style={{ fontFamily: "var(--font)", color: "var(--ink)" }}>
            {children}
          </div>
        </ToastProvider>
      </RouterProvider>
    </QueryClientProvider>
  );
}
