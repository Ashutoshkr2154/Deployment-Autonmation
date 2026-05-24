import type { Config } from "tailwindcss";

const config: Config = {
  content: [
    "./src/pages/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/components/**/*.{js,ts,jsx,tsx,mdx}",
    "./src/app/**/*.{js,ts,jsx,tsx,mdx}",
  ],
  darkMode: "class",
  theme: {
    extend: {
      colors: {
        sidebar: "#171717",
        "chat-bg": "#212121",
        "chat-input": "#2f2f2f",
        "chat-hover": "#2a2a2a",
        accent: "#10a37f",
      },
    },
  },
  plugins: [],
};

export default config;
