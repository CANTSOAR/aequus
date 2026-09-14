import type { Metadata } from "next";
import type { ReactNode } from "react";
import { DeploymentBanner, Footer, NetworkGuard } from "@/components/Banners";
import { Nav } from "@/components/Nav";
import { Providers } from "@/components/Providers";
import "./globals.css";

export const metadata: Metadata = {
  title: "Aequus — synthetic markets for anything",
  description:
    "Create a tradeable market pegged to any real-world thing and trade it against a vAMM. Prices kept honest by challenges, disputes, and validator votes. Testnet only.",
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en">
      <body className="flex min-h-screen flex-col">
        <Providers>
          <Nav />
          <DeploymentBanner />
          <NetworkGuard />
          <main className="mx-auto w-full max-w-6xl flex-1 px-4 py-8 sm:px-6 sm:py-10">
            {children}
          </main>
          <Footer />
        </Providers>
      </body>
    </html>
  );
}
