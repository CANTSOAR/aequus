import type { Config } from "tailwindcss";

const config: Config = {
  content: ["./src/**/*.{ts,tsx}"],
  theme: {
    extend: {
      colors: {
        ink: {
          950: "#080a0f",
          900: "#0d1017",
          850: "#12161f",
          800: "#171c28",
          750: "#1c2330",
          700: "#232c3d",
          600: "#2f3a4f",
          500: "#425169",
          400: "#5f6f8f",
          300: "#8a99b8",
          200: "#b4bfd6",
          100: "#dde3ef",
        },
        accent: {
          DEFAULT: "#5b86ff",
          dim: "#3f60c8",
          soft: "#12213f",
        },
        long: "#2bd08a",
        short: "#ff5d6c",
        warn: "#f0ad4a",
      },
      fontFamily: {
        mono: ["ui-monospace", "SFMono-Regular", "Menlo", "Consolas", "monospace"],
      },
      borderRadius: {
        xl: "0.875rem",
        "2xl": "1.125rem",
      },
      boxShadow: {
        card: "0 1px 2px rgba(0,0,0,0.3), 0 8px 24px -12px rgba(0,0,0,0.5)",
        glow: "0 0 0 1px rgba(91,134,255,0.35), 0 8px 30px -8px rgba(91,134,255,0.25)",
      },
      keyframes: {
        "pulse-ring": {
          "0%,100%": { opacity: "1" },
          "50%": { opacity: "0.35" },
        },
        "slide-up": {
          from: { opacity: "0", transform: "translateY(6px)" },
          to: { opacity: "1", transform: "translateY(0)" },
        },
      },
      animation: {
        "pulse-ring": "pulse-ring 1.8s ease-in-out infinite",
        "slide-up": "slide-up 0.18s ease-out",
      },
    },
  },
  plugins: [],
};

export default config;
