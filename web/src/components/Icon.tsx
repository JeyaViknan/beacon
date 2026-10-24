import { SYMBOLS } from "../symbols/fallback";
import type { SymbolName } from "../symbols/names";

/**
 * A symbol by its SF Symbols name, drawn as Beacon's own look-alike in the current text colour
 * (ADR 0016; the native iPhone app uses the real SF Symbols). Decorative unless `label`.
 */
export function Icon({ name, className = "size-6", label }: { name: SymbolName; className?: string; label?: string }) {
  const symbol = SYMBOLS[name];
  return (
    <svg
      viewBox={symbol.viewBox}
      fill="currentColor"
      className={`flex-none ${className}`}
      role={label ? "img" : undefined}
      aria-label={label}
      aria-hidden={label ? undefined : true}
      focusable="false"
      // Static markup from our own source (fallback.ts).
      dangerouslySetInnerHTML={{ __html: symbol.body }}
    />
  );
}
