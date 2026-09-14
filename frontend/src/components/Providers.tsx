"use client";

import "@rainbow-me/rainbowkit/styles.css";
import {
  createAuthenticationAdapter,
  darkTheme,
  RainbowKitAuthenticationProvider,
  RainbowKitProvider,
  type AuthenticationStatus,
} from "@rainbow-me/rainbowkit";
import { QueryClient, QueryClientProvider } from "@tanstack/react-query";
import {
  createContext,
  useContext,
  useEffect,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";
import { SiweMessage } from "siwe";
import { WagmiProvider } from "wagmi";
import { API_URL } from "@/lib/deployment";
import { chain, wagmiConfig } from "@/lib/wagmi";
import { ToastProvider } from "./ToastProvider";

interface AuthState {
  /** SIWE session status against the backend. */
  status: AuthenticationStatus;
  /** null = still probing, false = backend unreachable (SIWE disabled). */
  backendUp: boolean | null;
  /** Address the backend session is signed in as, if any. */
  signedInAddress?: string;
}

const AuthContext = createContext<AuthState>({
  status: "loading",
  backendUp: null,
});

export function useAuth(): AuthState {
  return useContext(AuthContext);
}

function extractAddress(data: unknown): string | undefined {
  if (!data || typeof data !== "object") return undefined;
  const obj = data as Record<string, unknown>;
  if (typeof obj.address === "string") return obj.address;
  const user = obj.user;
  if (user && typeof user === "object") {
    const a = (user as Record<string, unknown>).address;
    if (typeof a === "string") return a;
  }
  return undefined;
}

const queryClient = new QueryClient({
  defaultOptions: {
    queries: { staleTime: 4_000, refetchOnWindowFocus: false },
  },
});

export function Providers({ children }: { children: ReactNode }) {
  const [auth, setAuth] = useState<AuthState>({
    status: "loading",
    backendUp: null,
  });
  const verifyingRef = useRef(false);

  // Probe the backend session once on mount. If the backend is unreachable,
  // SIWE is disabled entirely and wallet connect works standalone.
  useEffect(() => {
    let cancelled = false;
    (async () => {
      try {
        const res = await fetch(`${API_URL}/auth/me`, {
          credentials: "include",
          signal: AbortSignal.timeout(4000),
        });
        if (cancelled) return;
        if (res.ok) {
          const data = await res.json().catch(() => null);
          setAuth({
            status: "authenticated",
            backendUp: true,
            signedInAddress: extractAddress(data),
          });
        } else {
          setAuth({ status: "unauthenticated", backendUp: true });
        }
      } catch {
        if (!cancelled) setAuth({ status: "unauthenticated", backendUp: false });
      }
    })();
    return () => {
      cancelled = true;
    };
  }, []);

  const adapter = useMemo(
    () =>
      createAuthenticationAdapter<string>({
        getNonce: async () => {
          const res = await fetch(`${API_URL}/auth/nonce`, {
            credentials: "include",
          });
          if (!res.ok) throw new Error("Failed to fetch SIWE nonce");
          const text = await res.text();
          try {
            const data = JSON.parse(text);
            if (typeof data === "string") return data;
            if (data && typeof data.nonce === "string") return data.nonce;
          } catch {
            /* plain-text nonce */
          }
          return text.trim().replace(/^"|"$/g, "");
        },
        createMessage: ({ nonce, address, chainId }) => {
          const message = new SiweMessage({
            domain: window.location.host,
            address,
            // ASCII only: EIP-4361's statement grammar rejects characters like
            // the em-dash, and the backend's (stricter) SIWE parser 400s on it.
            statement: "Sign in to Aequus (testnet - practice mode).",
            uri: window.location.origin,
            version: "1",
            chainId,
            nonce,
          });
          return message.prepareMessage();
        },
        verify: async ({ message, signature }) => {
          if (verifyingRef.current) return false;
          verifyingRef.current = true;
          try {
            const res = await fetch(`${API_URL}/auth/verify`, {
              method: "POST",
              credentials: "include",
              headers: { "Content-Type": "application/json" },
              body: JSON.stringify({ message, signature }),
            });
            if (!res.ok) return false;
            const address = new SiweMessage(message).address;
            setAuth({
              status: "authenticated",
              backendUp: true,
              signedInAddress: address,
            });
            return true;
          } catch {
            return false;
          } finally {
            verifyingRef.current = false;
          }
        },
        signOut: async () => {
          try {
            await fetch(`${API_URL}/auth/logout`, {
              method: "POST",
              credentials: "include",
              signal: AbortSignal.timeout(3000),
            });
          } catch {
            /* backend may not have a logout route — clear locally */
          }
          setAuth((a) => ({
            status: "unauthenticated",
            backendUp: a.backendUp,
          }));
        },
      }),
    [],
  );

  return (
    <WagmiProvider config={wagmiConfig}>
      <QueryClientProvider client={queryClient}>
        <RainbowKitAuthenticationProvider
          adapter={adapter}
          status={auth.status}
          enabled={auth.backendUp === true}
        >
          <RainbowKitProvider
            initialChain={chain}
            theme={darkTheme({
              accentColor: "#4f7cff",
              borderRadius: "small",
              fontStack: "system",
            })}
            appInfo={{ appName: "Aequus" }}
          >
            <AuthContext.Provider value={auth}>
              <ToastProvider>{children}</ToastProvider>
            </AuthContext.Provider>
          </RainbowKitProvider>
        </RainbowKitAuthenticationProvider>
      </QueryClientProvider>
    </WagmiProvider>
  );
}
