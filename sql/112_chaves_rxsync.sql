-- 112: as chaves do RXSync na API da Maria (DEC-313).
-- O que é: o SHA-256 das duas chaves do RXSync (nunca a chave): a dos eventos (o workflow 44 do rxsync-sistema manda o
-- lead novo, o chat do site e os avisos das clínicas) e a do conhecimento (a Action "Publicar na Maria" do
-- rxsync-sistema). A chave do conhecimento é separada da dos eventos (seção 8.2 do plano, DEC-256). As chaves ficam só
-- no Bitwarden do Jean, na config_segredos e nos segredos do GitHub do rxsync-sistema.
-- Quem usa: o 90 e o 91, pela ml.api_chave.
-- Pode rodar de novo: sim (ON CONFLICT DO NOTHING).
SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

INSERT INTO ml.marcas_chaves (marca, chave_hash, pode, rotulo) VALUES
  ('rxsync', 'ab5ddb0c7d035ffd25ea8b5df741b792cffe61a0560e2e7b16cf0705b7278ef2', ARRAY['eventos'], 'rxsync eventos 2026-12'),
  ('rxsync', '8f49c07526cb282ef9d2a41046aa3295ca150931f468e56868b16146f575b8d2', ARRAY['conhecimento'], 'rxsync conhecimento 2026-12')
ON CONFLICT (chave_hash) DO NOTHING;
