-- Teste: o grupo das ordens pelo catálogo, o registro e o limite das ordens diretas e o desfazer (sql/190; DEC-404,
-- DEC-406, DEC-407; travas 115, 116 e 119). Dados inventados. Publica o catálogo de verdade (manuais/ordens.json).
\set cat `cat manuais/ordens.json`
BEGIN;
SELECT ml.publicar_manual('ordens', :'cat', repeat('a', 40));
DO $t$
DECLARE r jsonb; i integer;
BEGIN
  -- O touch point nasce desligado e não construído: nada sai direto, tudo como hoje (trava 87).
  ASSERT NOT ml.touch_point_ligado('geral.ordens_diretas'), 'o geral.ordens_diretas nasceu ligado';
  r := ml.registrar_ordem_direta('pausar_missao', '{"missao_id": 1}', 'pausa a missão', 'whatsapp');
  ASSERT r->>'motivo' = 'desligado' AND (r->>'direta')::boolean IS false, 'saiu direto desligado: ' || r::text;
  ASSERT ml.desfazer_ultima_ordem()->>'motivo' = 'desligado', 'desfez desligado';

  -- O grupo é do catálogo (trava 116).
  ASSERT ml.grupo_da_ordem('pausar_missao', '{}') = 'direto', 'pausar não é direto';
  ASSERT ml.grupo_da_ordem('retomar_missao', '{}') = 'pode', 'retomar não pede o pode';
  ASSERT ml.grupo_da_ordem('aprovar_lote', '{}') = 'pode', 'aprovar lote não pede o pode';
  ASSERT ml.grupo_da_ordem('esquecer', '{}') = 'pode', 'esquecer não pede o pode';
  ASSERT ml.grupo_da_ordem('nao_responder_incluir', '{}') = 'direto', 'pôr nos números não é direto';
  ASSERT ml.grupo_da_ordem('nao_responder_tirar', '{}') = 'pode', 'tirar dos números não pede o pode';
  ASSERT ml.grupo_da_ordem('parar_tudo', '{}') = 'direto', 'parar tudo não é direto';
  ASSERT ml.grupo_da_ordem('desligar_parar_tudo', '{}') = 'pode', 'soltar o parar tudo não pede o pode';
  ASSERT ml.grupo_da_ordem('apagar_tudo', '{}') IS NULL, 'item fora do catálogo ganhou grupo';
  -- O touch point: ligar o que não manda a muita gente é direto; o resto pede o pode. Desligar é direto, menos a saída,
  -- os avisos de negócio e o aviso da IA.
  ASSERT ml.grupo_da_ordem('ligar_touch_point', '{"nome": "rxsync.lead"}') = 'direto', 'ligar rxsync.lead não é direto';
  ASSERT ml.grupo_da_ordem('ligar_touch_point', '{"nome": "rxsync.checkin"}') = 'pode', 'ligar rxsync.checkin não pede o pode';
  ASSERT ml.grupo_da_ordem('ligar_touch_point', '{"nome": "avx.mensagem_pedido"}') = 'pode', 'ligar a mensagem do pedido não pede o pode';
  ASSERT ml.grupo_da_ordem('desligar_touch_point', '{"nome": "rxsync.checkin"}') = 'direto', 'desligar não é direto';
  ASSERT ml.grupo_da_ordem('desligar_touch_point', '{"nome": "avx.saida"}') = 'pode', 'desligar a saída não pede o pode';
  ASSERT ml.grupo_da_ordem('desligar_touch_point', '{"nome": "rxsync.aviso_ia"}') = 'pode', 'desligar o aviso da IA não pede o pode';
  ASSERT ml.grupo_da_ordem('desligar_touch_point', '{"nome": "geral.avisos_de_negocio"}') = 'pode', 'desligar os avisos de negócio não pede o pode';
  ASSERT ml.grupo_da_ordem('desligar_touch_point', '{"nome": "rxsync_saida"}') IS NULL, 'nome inválido ganhou grupo';

  -- Ligado (o teste liga à mão, como o Jean liga depois).
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.ordens_diretas';
  ASSERT ml.touch_point_ligado('geral.ordens_diretas'), 'não ligou';
  ASSERT ml.desfazer_ultima_ordem()->>'motivo' = 'nada_a_desfazer', 'desfez sem ordem';
  r := ml.registrar_ordem_direta('aprovar_lote', '{"lote_id": "3"}', 'aprova o lote 3', 'whatsapp');
  ASSERT r->>'motivo' = 'pode', 'aprovar lote saiu direto: ' || r::text;
  r := ml.registrar_ordem_direta('apagar_tudo', '{}', 'apaga tudo', 'whatsapp');
  ASSERT r->>'motivo' = 'fora_do_catalogo', 'item fora do catálogo passou: ' || r::text;

  -- A direta registra, com os números longos mascarados.
  r := ml.registrar_ordem_direta('nao_responder_incluir', '{"numero": "47999990000"}', 'não responde o 47999990000', 'whatsapp');
  ASSERT (r->>'direta')::boolean, 'não saiu direto: ' || r::text;
  ASSERT (SELECT frase FROM ml.ordens_diretas WHERE id = (r->>'id')::bigint) NOT LIKE '%47999990000%', 'a frase guardou o número inteiro';

  -- O desfazer: o contrário com o grupo dele (tirar dos números pede o pode, DEC-407).
  r := ml.desfazer_ultima_ordem();
  ASSERT (r->>'ok')::boolean AND r->>'item' = 'nao_responder_tirar' AND r->>'grupo' = 'pode', 'desfazer errado: ' || r::text;
  ASSERT r->'campos'->>'numero' = '47999990000', 'o desfazer não levou os campos';

  -- Pausar e desfazer: retomar pede o pode. Parar tudo e desfazer: soltar pede o pode.
  r := ml.registrar_ordem_direta('desligar_touch_point', '{"nome": "rxsync.checkin"}', 'desliga o checkin', 'whatsapp');
  ASSERT (r->>'direta')::boolean, 'desligar não saiu direto';
  r := ml.desfazer_ultima_ordem();
  ASSERT r->>'item' = 'ligar_touch_point' AND r->>'grupo' = 'pode', 'religar o checkin não pede o pode: ' || r::text;

  -- O contrário direto sai pelo registro com o p_desfaz e marca a desfeita; desfazer de novo é desfazer o desfazer.
  r := ml.registrar_ordem_direta('ligar_touch_point', '{"nome": "rxsync.lead"}', 'liga o lead', 'whatsapp');
  r := ml.desfazer_ultima_ordem();
  ASSERT r->>'item' = 'desligar_touch_point' AND r->>'grupo' = 'direto', 'desfazer o ligar do lead errado: ' || r::text;
  i := (r->>'desfaz')::integer;
  r := ml.registrar_ordem_direta(r->>'item', r->'campos', 'desfaz', 'whatsapp', i);
  ASSERT (r->>'direta')::boolean, 'o desfazer direto não saiu';
  ASSERT (SELECT desfeita_em IS NOT NULL FROM ml.ordens_diretas WHERE id = i), 'a ordem desfeita não ficou marcada';

  -- O que não tem contrário não se desfaz por aqui.
  r := ml.registrar_ordem_direta('pedir_parecer', '{"missao_id": 1}', 'me faz o parecer', 'whatsapp');
  ASSERT ml.desfazer_ultima_ordem()->>'motivo' = 'sem_contrario', 'desfez o que não tem contrário';

  -- Só em até 24 horas.
  UPDATE ml.ordens_diretas SET feita_em = now() - interval '25 hours';
  ASSERT ml.desfazer_ultima_ordem()->>'motivo' = 'nada_a_desfazer', 'desfez depois de 24 horas';

  -- O limite: 20 por hora; a 21ª espera o pode (trava 119).
  DELETE FROM ml.ordens_diretas;
  FOR i IN 1..20 LOOP
    r := ml.registrar_ordem_direta('pedir_parecer', '{"missao_id": 1}', 'parecer', 'whatsapp');
    ASSERT (r->>'direta')::boolean, 'a ordem ' || i || ' não saiu direto';
  END LOOP;
  r := ml.registrar_ordem_direta('pedir_parecer', '{"missao_id": 1}', 'parecer', 'whatsapp');
  ASSERT r->>'motivo' = 'limite', 'a 21ª da hora saiu direto: ' || r::text;

  -- A limpeza tira o que passa de 30 dias.
  UPDATE ml.ordens_diretas SET feita_em = now() - interval '31 days';
  ASSERT ml.limpar_ordens_diretas() = 20, 'a limpeza não tirou as antigas';
END
$t$;
ROLLBACK;
