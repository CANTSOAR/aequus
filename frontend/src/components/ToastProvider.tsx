"use client";

import {
  createContext,
  useCallback,
  useContext,
  useMemo,
  useRef,
  useState,
  type ReactNode,
} from "react";

export type ToastKind = "pending" | "success" | "error" | "info";

interface Toast {
  id: number;
  kind: ToastKind;
  message: string;
}

interface ToastApi {
  push: (kind: ToastKind, message: string) => number;
  update: (id: number, kind: ToastKind, message: string) => void;
  dismiss: (id: number) => void;
}

const ToastContext = createContext<ToastApi | null>(null);

export function useToasts(): ToastApi {
  const ctx = useContext(ToastContext);
  if (!ctx) throw new Error("useToasts must be used inside <ToastProvider>");
  return ctx;
}

const AUTO_DISMISS_MS = 6500;

const STYLE: Record<ToastKind, string> = {
  pending: "border-accent/60 text-ink-100",
  success: "border-long/60 text-ink-100",
  error: "border-short/60 text-ink-100",
  info: "border-ink-500 text-ink-200",
};

const ICON: Record<ToastKind, ReactNode> = {
  pending: (
    <span className="inline-block h-3 w-3 shrink-0 animate-spin rounded-full border border-accent border-t-transparent" />
  ),
  success: <span className="shrink-0 text-long">✓</span>,
  error: <span className="shrink-0 text-short">✕</span>,
  info: <span className="shrink-0 text-ink-300">i</span>,
};

export function ToastProvider({ children }: { children: ReactNode }) {
  const [toasts, setToasts] = useState<Toast[]>([]);
  const nextId = useRef(1);
  const timers = useRef(new Map<number, ReturnType<typeof setTimeout>>());

  const dismiss = useCallback((id: number) => {
    setToasts((t) => t.filter((x) => x.id !== id));
    const timer = timers.current.get(id);
    if (timer) clearTimeout(timer);
    timers.current.delete(id);
  }, []);

  const scheduleDismiss = useCallback(
    (id: number, kind: ToastKind) => {
      const existing = timers.current.get(id);
      if (existing) clearTimeout(existing);
      if (kind !== "pending") {
        timers.current.set(
          id,
          setTimeout(() => dismiss(id), AUTO_DISMISS_MS),
        );
      }
    },
    [dismiss],
  );

  const push = useCallback(
    (kind: ToastKind, message: string) => {
      const id = nextId.current++;
      setToasts((t) => [...t.slice(-4), { id, kind, message }]);
      scheduleDismiss(id, kind);
      return id;
    },
    [scheduleDismiss],
  );

  const update = useCallback(
    (id: number, kind: ToastKind, message: string) => {
      setToasts((t) =>
        t.some((x) => x.id === id)
          ? t.map((x) => (x.id === id ? { ...x, kind, message } : x))
          : [...t.slice(-4), { id, kind, message }],
      );
      scheduleDismiss(id, kind);
    },
    [scheduleDismiss],
  );

  const api = useMemo(() => ({ push, update, dismiss }), [push, update, dismiss]);

  return (
    <ToastContext.Provider value={api}>
      {children}
      <div className="pointer-events-none fixed bottom-4 right-4 z-50 flex w-80 flex-col gap-2">
        {toasts.map((t) => (
          <button
            key={t.id}
            type="button"
            onClick={() => dismiss(t.id)}
            className={`pointer-events-auto flex items-start gap-2 rounded-md border bg-ink-850/95 px-3 py-2 text-left text-sm shadow-lg backdrop-blur ${STYLE[t.kind]}`}
          >
            <span className="mt-0.5">{ICON[t.kind]}</span>
            <span className="break-words">{t.message}</span>
          </button>
        ))}
      </div>
    </ToastContext.Provider>
  );
}
