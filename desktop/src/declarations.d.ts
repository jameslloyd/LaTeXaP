declare module "nspell" {
  export interface NSpellInstance {
    correct(word: string): boolean;
    suggest(word: string): string[];
    add(word: string, model?: string): NSpellInstance;
    remove(word: string): NSpellInstance;
  }

  export default function nspell(
    dict: { aff: string; dic: string } | string,
    dic?: string
  ): NSpellInstance;
}

declare module "virtual:dictionary-en-gb" {
  export const aff: string;
  export const dic: string;
}
