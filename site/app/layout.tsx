import type { Metadata, Viewport } from "next";
import "./globals.css";

const basePath = "/project/usaige";

export const metadata: Metadata = {
  metadataBase: new URL("https://pmrichq.com"),
  title: "usAIge — AI usage and agent status, always in sight",
  description: "A native floating rail for macOS, with apps for iPhone, iPad, and Apple Watch, that shows the limits of 15 AI tools and the status of every agent session.",
  icons: { icon: `${basePath}/app-icon.png`, apple: `${basePath}/app-icon.png` },
  openGraph: {
    title: "usAIge — Your AI work, still breathing",
    description: "Live limits for 15 AI tools and the status of every agent session, on your Mac, iPhone, iPad, and Apple Watch.",
    type: "website",
  },
};

export const viewport: Viewport = {
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#ffffff" },
    { media: "(prefers-color-scheme: dark)", color: "#000000" },
  ],
  colorScheme: "light dark",
};

export default function RootLayout({ children }: Readonly<{ children: React.ReactNode }>) {
  return (
    <html lang="en">
      <head />
      <body>{children}</body>
    </html>
  );
}
