// Types for the search index built by vite.config.ts.
declare module 'virtual:slide-search' {
  const entries: { no: number; title: string; alias: string; section: string; text: string; note: string; extra: string }[]
  export default entries
}
