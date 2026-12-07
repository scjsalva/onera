// The server-rendered page is compiled as the root app's template, so text a
// person typed - a note, a description, a name - is part of that template.
// With Vue's usual {{ }} it would be evaluated. These delimiters start with
// "<", which escaped text can never contain once the browser has parsed it,
// so nothing anyone types can open an expression. Components are compiled
// ahead of time and keep {{ }}.
export const PAGE_DELIMITERS = ['<%=', '%>'];
