import { defineConfig } from 'astro/config';

export default defineConfig({
  site: 'https://frankhildebrandt.github.io',
  base: '/ios-verschlafen-app',
  trailingSlash: 'always',
  output: 'static',
});
