import js from '@eslint/js'
import a11y from 'eslint-plugin-jsx-a11y'
import reactHooks from 'eslint-plugin-react-hooks'
import tseslint from 'typescript-eslint'

export default tseslint.config(
  { ignores: ['dist', 'src/api/schema.d.ts', 'test-results', 'playwright-report'] },
  js.configs.recommended,
  ...tseslint.configs.recommended,
  a11y.flatConfigs.recommended,
  {
    files: ['**/*.{ts,tsx}'],
    plugins: { 'react-hooks': reactHooks },
    rules: { 'react-hooks/rules-of-hooks': 'error', 'react-hooks/exhaustive-deps': 'error' },
  },
  {
    // Node scripts; the parts they run in a page use `window`.
    files: ['tool/**/*.mjs'],
    languageOptions: { globals: Object.fromEntries(['process', 'console', 'fetch', 'URL', 'window'].map((name) => [name, 'readonly'])) },
  },
  {
    // ADR-015: the media provider stays behind one file.
    files: ['src/**/*.{ts,tsx}'],
    ignores: ['src/features/sessions/livekitMediaSession.ts'],
    rules: { 'no-restricted-imports': ['error', { paths: ['livekit-client'] }] },
  },
)
