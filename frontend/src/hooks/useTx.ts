"use client";

import { useCallback, useState } from "react";
import { usePublicClient, useWriteContract } from "wagmi";
import { useToasts } from "@/components/ToastProvider";
import { friendlyError } from "@/lib/errors";

type WriteArgs = Parameters<
  ReturnType<typeof useWriteContract>["writeContractAsync"]
>[0];

/**
 * Send a contract write with full toast lifecycle:
 * confirm-in-wallet → pending → confirmed / reverted (with the protocol's
 * custom error names translated into human words).
 */
export function useTx() {
  const publicClient = usePublicClient();
  const { writeContractAsync } = useWriteContract();
  const { push, update } = useToasts();
  const [busy, setBusy] = useState(false);

  const send = useCallback(
    async (label: string, args: WriteArgs): Promise<boolean> => {
      setBusy(true);
      const id = push("pending", `${label} — confirm in your wallet…`);
      try {
        const hash = await writeContractAsync(args);
        update(id, "pending", `${label} — transaction pending…`);
        if (!publicClient) throw new Error("No RPC client available");
        const receipt = await publicClient.waitForTransactionReceipt({ hash });
        if (receipt.status === "success") {
          update(id, "success", `${label} — confirmed.`);
          return true;
        }
        update(id, "error", `${label} — transaction reverted on chain.`);
        return false;
      } catch (err) {
        update(id, "error", `${label} — ${friendlyError(err)}`);
        return false;
      } finally {
        setBusy(false);
      }
    },
    [publicClient, push, update, writeContractAsync],
  );

  return { send, busy };
}
