// Compara JSON pelo conteúdo, não pelo texto: a ordem das chaves e o espaço não contam (a ordem dos itens de uma lista
// conta). O mesmo módulo da RXSync (scripts/conteudo_json.mjs do rxsync-sistema), para os conferidores serem iguais
// (DEC-438). Quem usa: backup_n8n.mjs, conjuntos_regras.mjs, saida_negocio.mjs e conferir_n8n.mjs (que confere o próprio módulo). Sem dependência.
export function canonico(v) {
  if (Array.isArray(v)) return v.map(canonico);
  if (v && typeof v === 'object') return Object.fromEntries(Object.keys(v).sort().map(k => [k, canonico(v[k])]));
  return v;
}
export const mesmoConteudo = (a, b) => JSON.stringify(canonico(a)) === JSON.stringify(canonico(b));
// Texto JSON (de arquivo) contra texto JSON: ilegível nunca é igual.
export function mesmoConteudoTexto(a, b) { try { return mesmoConteudo(JSON.parse(a), JSON.parse(b)); } catch { return false; } }
