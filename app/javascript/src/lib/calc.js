// Works out a typed sum: + − × ÷ and brackets, with brackets first, then × ÷,
// then + −, left to right. Brackets left open are closed at the end. Returns
// null for anything that isn't a whole, finite sum.
export function evaluate(expression) {
  let src = String(expression ?? '')
    .replace(/×/g, '*').replace(/÷/g, '/').replace(/−/g, '-')
    .replace(/,/g, '').replace(/\s+/g, '');
  if (!src) return null;
  src += ')'.repeat(Math.max(0, (src.match(/\(/g) || []).length - (src.match(/\)/g) || []).length));

  let i = 0;
  const fail = () => { throw new Error('bad sum'); };

  function number() {
    const match = /^(\d+\.?\d*|\.\d+)/.exec(src.slice(i));
    if (!match) fail();
    i += match[0].length;
    return parseFloat(match[0]);
  }

  function factor() {
    if (src[i] === '-') { i += 1; return -factor(); }
    if (src[i] === '+') { i += 1; return factor(); }
    if (src[i] === '(') {
      i += 1;
      const value = sum();
      if (src[i] !== ')') fail();
      i += 1;
      return value;
    }
    return number();
  }

  function product() {
    let value = factor();
    while (src[i] === '*' || src[i] === '/') {
      const op = src[i];
      i += 1;
      const right = factor();
      if (op === '/' && right === 0) fail();
      value = op === '*' ? value * right : value / right;
    }
    return value;
  }

  function sum() {
    let value = product();
    while (src[i] === '+' || src[i] === '-') {
      const op = src[i];
      i += 1;
      const right = product();
      value = op === '+' ? value + right : value - right;
    }
    return value;
  }

  try {
    const value = sum();
    return i === src.length && Number.isFinite(value) ? value : null;
  } catch {
    return null;
  }
}

// A result as a plain figure for a money field: rounded to the currency's
// places, no grouping, no trailing zeros.
export function toField(value, places = 2) {
  return String(Number(value.toFixed(places)));
}
