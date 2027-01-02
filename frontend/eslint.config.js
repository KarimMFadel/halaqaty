import js from '@eslint/js'
import a11y from 'eslint-plugin-jsx-a11y'
import reactHooks from 'eslint-plugin-react-hooks'
import tseslint from 'typescript-eslint'

// Each provider stays behind one file: media by ADR-015, sign-in with its error codes by ADR-049.
const mediaProvider = { packages: 'livekit-client' }
const signInProvider = { packages: '@?firebase', codes: '^auth/' }

const anyString = (pattern, inside, message) => {
  const regex = pattern.replaceAll('/', '\\u002F')
  return [`${inside} Literal[value=/${regex}/]`, `${inside} TemplateElement[value.raw=/${regex}/]`].map((selector) => ({ selector: selector.trim(), message }))
}

// One list for both, because a later block replaces the whole rule of an earlier one.
const keepBehindOneFile = (...providers) => ({
  'no-restricted-imports': ['error', { patterns: providers.map(({ packages }) => ({ regex: `^${packages}(/|$)`, message: 'Use the file that holds this provider.' })) }],
  'no-restricted-syntax': [
    'error',
    ...providers.flatMap(({ packages, codes }) => [
      // `import()` of a value or a type, quoted or as a template.
      ...['ImportExpression', 'TSImportType'].flatMap((place) => anyString(`^${packages}(/|$)`, place, 'Use the file that holds this provider.')),
      ...(codes ? anyString(codes, '', 'Use the neutral name of this failure.') : []),
    ]),
  ],
})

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
  { files: ['src/**/*.{ts,tsx}'], rules: keepBehindOneFile(mediaProvider, signInProvider) },
  { files: ['src/features/sessions/livekitMediaSession.ts'], rules: keepBehindOneFile(signInProvider) },
  { files: ['src/auth/identity.ts', 'src/auth/identity.test.ts'], rules: keepBehindOneFile(mediaProvider) },
)
