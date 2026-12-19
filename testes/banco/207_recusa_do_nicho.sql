-- Dados inventados. Teste: o "bora trabalhar" diz qual nicho recusou (sql/207; DEC-445). A recusa nicho_sem_abertura
-- traz em nichos todos os nichos das frentes sem a lista e sem roteiro, com o nome como o Jean escreveu, sem repetir e
-- sem os que existem; a cerca inteira continua não ligando, e o registro do comando guarda só o motivo.
BEGIN;
DO $t$
DECLARE r jsonb; base jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  INSERT INTO ml.roteiros (negocio, nicho, versao, abertura_a) VALUES ('rxsync', 'Fisioterapeutas', 1, 'Oi! Pergunta inventada?');
  base := jsonb_build_object('verba_mes', 150, 'teto_dia', 25);

  -- Um nicho desconhecido: o nome como o Jean escreveu, com o acento e a maiúscula.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base || jsonb_build_object('frentes',
    '[{"negocio": "rxsync", "nicho": "Padarias Artesanais", "cidade": "Cidade Exemplo"}]'::jsonb)));
  ASSERT r->>'motivo' = 'nicho_sem_abertura' AND r->'nichos' = '["Padarias Artesanais"]'::jsonb, 'um nicho: ' || r::text;
  ASSERT NOT (r->>'ok')::boolean, 'a recusa veio com ok';

  -- Dois desconhecidos, um repetido noutra cidade, e um que existe (o roteiro): só os dois, uma vez cada.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base || jsonb_build_object('frentes',
    '[{"negocio": "rxsync", "nicho": "fisioterapeutas", "cidade": "Cidade Exemplo"},
      {"negocio": "rxsync", "nicho": "Óticas", "cidade": "Cidade Exemplo"},
      {"negocio": "rxsync", "nicho": "Óticas", "cidade": "Vila Inventada"},
      {"negocio": "rxsync", "nicho": "  pet shops  ", "cidade": "Vila Inventada"}]'::jsonb)));
  ASSERT r->>'motivo' = 'nicho_sem_abertura', 'o motivo: ' || r::text;
  ASSERT r->'nichos' @> '["Óticas", "pet shops"]'::jsonb AND jsonb_array_length(r->'nichos') = 2, 'os dois nichos: ' || r::text;

  -- O nicho vazio não vira nome; a recusa vem com a lista vazia.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base || jsonb_build_object('frentes',
    '[{"negocio": "rxsync", "nicho": "", "cidade": "Cidade Exemplo"}]'::jsonb)));
  ASSERT r->>'motivo' = 'nicho_sem_abertura' AND r->'nichos' = '[]'::jsonb, 'o nicho vazio: ' || r::text;

  -- O nome longo vem cortado em 60 letras.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base || jsonb_build_object('frentes',
    jsonb_build_array(jsonb_build_object('negocio', 'rxsync', 'nicho', repeat('x', 90), 'cidade', 'Cidade Exemplo')))));
  ASSERT length(r->'nichos'->>0) = 60, 'o nome longo: ' || r::text;

  -- Nada gravado: a cerca não ligou, e o registro do comando guarda só o motivo, nunca o nome.
  ASSERT (SELECT estado FROM ml.cerca) = 'sem_cerca', 'a recusa gravou a cerca';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.comandos c WHERE c::text LIKE '%Padarias%'), 'o nome foi ao registro';

  -- Os outros motivos não mudaram: a cidade, a região e a cerca vazia.
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base || jsonb_build_object('frentes',
    '[{"negocio": "rxsync", "nicho": "fisioterapeutas", "cidade": "1"}]'::jsonb)))->>'motivo' = 'cidade_invalida', 'a cidade';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base || '{"regiao": "Marte"}'::jsonb))->>'motivo' = 'regiao_invalida', 'a região';
  ASSERT ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base))->>'motivo' = 'cerca_incompleta', 'a cerca vazia';
  ASSERT NOT (ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base || jsonb_build_object('frentes',
    '[{"negocio": "rxsync", "nicho": "fisioterapeutas", "cidade": "1"}]'::jsonb))) ? 'nichos'), 'outro motivo com nichos';

  -- O nicho que existe liga, como antes.
  r := ml.bora_trabalhar(jsonb_build_object('acao', 'ligar', 'cerca', base || jsonb_build_object('frentes',
    '[{"negocio": "rxsync", "nicho": "Fisioterapeutas", "cidade": "Cidade Exemplo"}]'::jsonb)));
  ASSERT (r->>'ok')::boolean, 'o nicho do roteiro não ligou: ' || r::text;
END
$t$;
ROLLBACK;
