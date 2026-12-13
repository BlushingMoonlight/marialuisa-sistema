-- Teste: os casos da revisão dos retornos (DEC-182, DEC-189). O retorno em partes conta uma vez; o perdido sem resposta
-- volta a interessado quando a pessoa escreve; depois do retorno do "agora não", o fim não sai logo depois dele, e sim 3
-- dias úteis depois (DEC-364), conferido numa data fixa para o teste não depender do dia em que roda; o retorno velho na
-- fila não muda a parte que já saiu; quem espera o Jean não recebe retorno. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; k3 bigint; rel bigint; rel2 bigint; rel3 bigint; f bigint; x record; n int;
  h1 text := encode(sha256('r58a'::bytea), 'hex'); h2 text := encode(sha256('r58b'::bytea), 'hex');
  h3 text := encode(sha256('r58c'::bytea), 'hex');
  b jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','arquitetos',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "arquitetos"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','E1','numero','11 3456-' || '0941','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','E2','numero','11 3456-' || '0942','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','E3','numero','11 3456-' || '0943','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id IN (k, k2, k3) AND direcao = 'saida';

  -- O retorno separado em 2 partes conta uma vez.
  PERFORM ml.receber_mensagem(h1, h1, false, 'Pode me contar mais?', 'texto', '{}');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  rel := (SELECT r2.id FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k);
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '10 days' WHERE id = rel;
  PERFORM ml.agendar_retorno(rel);
  r := ml.gravar_retorno(rel, E'Oi, tudo bem?\n\nConseguiu ver o que mandei?');
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE retorno AND contato_id = k) = 2, 'o retorno não saiu em 2 partes';
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE retorno AND contato_id = k;
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT x.retornos_feitos = 1, 'o retorno em 2 partes contou ' || x.retornos_feitos;

  -- O interessado que a cadência deu como perdido volta a interessado quando escreve.
  UPDATE ml.relacoes SET retornos_feitos = 2, ultimo_retorno_em = now() - interval '10 days', retorno_em = now() - interval '1 minute' WHERE id = rel;
  r := ml.fim_dos_retornos(rel);
  PERFORM ml.receber_mensagem(h1, h1, false, 'Opa, desculpa, quero sim saber mais', 'texto', '{}');
  f := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k AND direcao = 'entrada');
  r := ml.gravar_resposta(f, k, 'Claro, te conto.', NULL, NULL, NULL, 'interessado');
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT x.etapa = 'interessado' AND x.aberta AND x.fim IS NULL AND x.motivo_perda IS NULL, 'o perdido sem resposta não voltou: ' || row_to_json(x)::text;
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND texto LIKE 'Etapa: interessado, voltou a escrever%'), 'a linha do tempo da volta';

  -- O "agora não" com data: o retorno na data; depois dele, o fim 3 dias úteis depois (um retorno só, DEC-364).
  PERFORM ml.receber_mensagem(h3, h3, false, 'Agora não, me chama em março', 'texto', '{}');
  f := (SELECT max(id) FROM ml.mensagens WHERE contato_id = k3 AND direcao = 'entrada');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k3;
  r := ml.gravar_resposta(f, k3, 'Combinado.', NULL, to_char(now() + interval '90 days', 'YYYY-MM-DD'), NULL, 'agora_nao');
  rel3 := (SELECT r2.id FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k3);
  UPDATE ml.mensagens SET estado='enviada', enviada_em = now() WHERE contato_id = k3 AND estado = 'na_fila';
  -- A data chegou (tudo 91 dias para trás).
  UPDATE ml.relacoes SET volta_em = (now() - interval '1 day')::date, retorno_base_em = retorno_base_em - interval '91 days' WHERE id = rel3;
  PERFORM ml.agendar_retorno(rel3);
  f := (ml.gravar_retorno(rel3, 'Oi, março chegou')->>'na_fila')::bigint;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE id = f;
  SELECT * INTO x FROM ml.relacoes WHERE id = rel3;
  -- 3 dias úteis são pelo menos 3 dias corridos, em qualquer dia da semana.
  ASSERT x.retornos_feitos = 1 AND x.retorno_em >= now() + interval '3 days' - interval '1 minute', 'o fim do agora não: ' || row_to_json(x)::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel3), 'o fim do agora não saiu na hora';
  -- A data de referência fixa: o retorno numa sexta (06/03/2026, 13h em Brasília), o fim na quarta seguinte, sem contar o
  -- fim de semana.
  UPDATE ml.relacoes SET ultimo_retorno_em = timestamptz '2026-03-06 13:00-03' WHERE id = rel3;
  PERFORM ml.agendar_retorno(rel3);
  SELECT * INTO x FROM ml.relacoes WHERE id = rel3;
  ASSERT x.retorno_em = timestamptz '2026-03-11 13:00-03', 'o fim do agora não, na data fixa: ' || row_to_json(x)::text;

  -- O retorno velho em 2 partes, a primeira já enviada: só a que ficou na fila sai.
  PERFORM ml.receber_mensagem(h2, h2, false, 'Quero marcar', 'texto', '{}');
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k2;
  rel2 := (SELECT r2.id FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k2);
  UPDATE ml.mensagens SET estado='enviada', enviada_em = now() WHERE contato_id = k2 AND estado = 'na_fila';
  UPDATE ml.relacoes SET retorno_base_em = now() - interval '10 days' WHERE id = rel2;
  PERFORM ml.agendar_retorno(rel2);
  f := (ml.gravar_retorno(rel2, E'Oi, tudo certo?\n\nPodemos marcar?')->>'na_fila')::bigint;
  UPDATE ml.mensagens SET estado='enviada', enviada_em = now() WHERE id = f;
  UPDATE ml.mensagens SET criada_em = now() - interval '21 hours' WHERE contato_id = k2 AND retorno;
  PERFORM * FROM ml.fila_para_enviar(5, '{}');
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = f) = 'enviada', 'a parte que saiu foi descartada';
  ASSERT (SELECT estado || ':' || motivo FROM ml.mensagens WHERE parte_de = f) = 'descartada:retorno_velho', 'a parte velha ficou na fila';
  -- Quem espera o Jean (precisa do Jean) não recebe retorno.
  UPDATE ml.relacoes SET retornos_feitos = 0, ultimo_retorno_em = NULL, retorno_base_em = now() - interval '10 days' WHERE id = rel2;
  PERFORM ml.agendar_retorno(rel2);
  ASSERT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel2), 'o retorno do lead não veio';
  UPDATE ml.contatos SET estado = 'precisa_do_jean' WHERE id = k2;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) WHERE relacao_id = rel2) AND NOT ml.retorno_vale(rel2), 'retorno a quem espera o Jean';
END
$t$;
ROLLBACK;
