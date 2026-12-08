import { describe, expect, it } from 'vitest';
import { evaluate, toField } from '../../app/javascript/src/lib/calc.js';

describe('evaluate', () => {
  it('does brackets, then × ÷, then + −', () => {
    expect(evaluate('2+3×4')).toBe(14);
    expect(evaluate('(2+3)×4')).toBe(20);
    expect(evaluate('100−20÷4×2')).toBe(90);
    expect(evaluate('10-4-3')).toBe(3);
    expect(evaluate('1,200/3')).toBe(400);
  });

  it('handles signs, decimals and brackets left open', () => {
    expect(evaluate('-5+2')).toBe(-3);
    expect(evaluate('.5×4')).toBe(2);
    expect(evaluate('3×(2+1')).toBe(9);
  });

  it('gives null for anything that is not a sum', () => {
    for (const bad of ['', '5+', '×3', '4÷0', '2..3', '1)']) expect(evaluate(bad)).toBeNull();
  });
});

describe('toField', () => {
  it('rounds to the currency and drops trailing zeros', () => {
    expect(toField(1000 / 3)).toBe('333.33');
    expect(toField(250)).toBe('250');
    expect(toField(1000 / 3, 0)).toBe('333');
  });
});
