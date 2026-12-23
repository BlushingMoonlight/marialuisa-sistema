-- Teste: o pedido de reunião num aviso só (sql/320, DEC-575; travas 32 e 111). Com o contato no JSON, o contexto diz quem é a pessoa (o nome, a
-- marca e o final do número) nos três avisos; o texto antigo, sem JSON, e o JSON sem o contato não trazem nada; e o aviso conta como dito na
-- hora daquele contato, para o resumo do dia não repetir. Nomes inventados.
BEGIN;
DO $t$
DECLARE h text := encode(sha256(convert_to('reuniao320', 'UTF8')), 'hex'); r jsonb; m bigint; k bigint; ev text;
BEGIN
  PERFORM ml.marcar_numero(true);
  UPDATE ml.estado_geral SET parado = false;
  r := ml.criar_missao(jsonb_build_object('objetivo','o','publico','p','em_nome_de','o Jean','aprovar_antes',true,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb),
        jsonb_build_array(jsonb_build_object('tipo','pessoa','nome','Lorena Inventada','numero','11 3456-' || '7320','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','s','base_legal','b')));
  m := (r->>'missao_id')::bigint;
  SELECT id INTO k FROM ml.contatos WHERE numero_hmac = h;
  UPDATE ml.contatos SET marca = 'rxsync' WHERE id = k;
  FOREACH ev IN ARRAY ARRAY['reuniao', 'ficha_de_passagem', 'ficha_secretaria'] LOOP
    r := ml.contexto_do_aviso(ev, m::text, jsonb_build_object('junto', true, 'contato', k, 'reuniao', 'x')::text);
    ASSERT r->>'nome' = 'Lorena Inventada' AND r->>'marca' = 'RXSync' AND r->>'final' = '7320', ev || ' sem quem é: ' || COALESCE(r::text, 'nada');
    ASSERT ml.contexto_do_aviso(ev, m::text, 'Lorena Inventada pediu uma reunião quinta, às 10h (o lote 42)') IS NULL, ev || ': o texto antigo trouxe contexto';
    ASSERT ml.contexto_do_aviso(ev, m::text, '{"junto": true, "reuniao": "x"}') IS NULL, ev || ': sem o contato, chutou';
    ASSERT NOT ml.aviso_para_o_resumo(ev, m, jsonb_build_object('junto', true, 'contato', k)::text), ev || ' foi para o resumo';
    ASSERT ml.contato_do_aviso(ev, jsonb_build_object('junto', true, 'contato', k)::text) = k, ev || ': não conta como dito na hora';
  END LOOP;
END
$t$;
ROLLBACK;
