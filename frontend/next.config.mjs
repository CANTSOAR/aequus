/** @type {import('next').NextConfig} */
const nextConfig = {
  reactStrictMode: true,
  webpack: (config) => {
    // Optional pretty-printer deps referenced by walletconnect's logger;
    // not needed in the browser bundle.
    config.externals.push('pino-pretty', 'lokijs', 'encoding');
    // React Native storage referenced (optionally) by the MetaMask SDK —
    // not needed in a web bundle.
    config.resolve.alias = {
      ...config.resolve.alias,
      '@react-native-async-storage/async-storage': false,
    };
    return config;
  },
};

export default nextConfig;
