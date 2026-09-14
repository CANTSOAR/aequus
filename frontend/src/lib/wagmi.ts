import { connectorsForWallets } from "@rainbow-me/rainbowkit";
import {
  coinbaseWallet,
  injectedWallet,
  metaMaskWallet,
  rainbowWallet,
  walletConnectWallet,
} from "@rainbow-me/rainbowkit/wallets";
import { createConfig, http } from "wagmi";
import { baseSepolia } from "wagmi/chains";
import { deployment } from "./deployment";

export const chain = baseSepolia;

const projectId = process.env.NEXT_PUBLIC_WC_PROJECT_ID;

// Without a WalletConnect projectId we only offer wallets that don't need
// one (injected/MetaMask extension), so local dev works out of the box.
const wallets = projectId
  ? [
      {
        groupName: "Wallets",
        wallets: [
          injectedWallet,
          metaMaskWallet,
          rainbowWallet,
          coinbaseWallet,
          walletConnectWallet,
        ],
      },
    ]
  : [{ groupName: "Wallets", wallets: [injectedWallet] }];

const connectors = connectorsForWallets(wallets, {
  appName: "Aequus",
  projectId: projectId || "AEQUUS_NO_WALLETCONNECT",
});

export const wagmiConfig = createConfig({
  chains: [baseSepolia],
  connectors,
  transports: {
    [baseSepolia.id]: http(deployment.rpcUrl),
  },
  ssr: true,
});
