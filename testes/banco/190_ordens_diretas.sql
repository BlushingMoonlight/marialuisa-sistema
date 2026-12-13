-- Teste: o grupo das ordens pelo catálogo, o registro e o limite das ordens diretas e o desfazer (sql/190; DEC-404,
-- DEC-406, DEC-407; travas 115, 116 e 119). Dados inventados. Publica o catálogo de verdade (manuais/ordens.json).
\set cat `cat manuais/ordens.json`
BEGIN;
SELECT ml.publicar_manual('ordens', :'cat', repeat('a', 40));
DO $t$
DECLARE r jsonb; i integer;
BEGIN
  -- O touch point nasce desligado: nada sai direto, tudo como hoje (trava 87).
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

  -- A direta registra sem o número: a frase e os campos mascarados, o "numero" fora; ficam o HMAC e o final.
  r := ml.registrar_ordem_direta('nao_responder_incluir', jsonb_build_object('numero', '47999990000', 'numero_hmac', repeat('a', 64), 'final', '0000', 'rotulo', 'gráfica 4799999 0000'), 'não responde o 47999990000', 'whatsapp');
  ASSERT (r->>'direta')::boolean, 'não saiu direto: ' || r::text;
  ASSERT (SELECT frase FROM ml.ordens_diretas WHERE id = (r->>'id')::bigint) NOT LIKE '%47999990000%', 'a frase guardou o número inteiro';
  ASSERT (SELECT NOT (campos ? 'numero') AND campos->>'numero_hmac' = repeat('a', 64) AND campos->>'final' = '0000'
            AND campos::text !~ '4799999' FROM ml.ordens_diretas WHERE id = (r->>'id')::bigint), 'os campos guardaram o número';

  -- O desfazer: o contrário com o grupo dele (tirar dos números pede o pode, DEC-407).
  r := ml.desfazer_ultima_ordem();
  ASSERT (r->>'ok')::boolean AND r->>'item' = 'nao_responder_tirar' AND r->>'grupo' = 'pode', 'desfazer errado: ' || r::text;
  ASSERT r->'campos'->>'numero' IS NULL AND r->'campos'->>'numero_hmac' = repeat('a', 64), 'o desfazer não usa o HMAC: ' || r::text;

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

-- A tradução no 17: a ml.guardar_ordem decide pelo catálogo e pelo banco (trava 116).
DO $t$
DECLARE r jsonb; n integer;
BEGIN
  DELETE FROM ml.ordens_diretas;
  -- Desligado: tudo espera o pode, como antes (o pedir_parecer também, pela CHECK nova).
  UPDATE ml.touch_points SET ligado = false WHERE nome = 'geral.ordens_diretas';
  r := ml.guardar_ordem('pedir_parecer', '{"missao_id": 1}', 'me faz o parecer');
  ASSERT NOT (r->>'direta')::boolean AND r->>'comando' = 'pedir_parecer', 'desligado, saiu direto: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.ordens_diretas) = 0, 'desligado, registrou';
  r := ml.guardar_ordem('desfazer', '{}', 'desfaz');
  ASSERT r->>'motivo' = 'desfazer_desligado', 'desfazer desligado: ' || r::text;

  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.ordens_diretas';
  -- Direto: sai, registra e descarta a pendente.
  r := ml.guardar_ordem('pausar_missao', '{"missao_id": 1}', 'pausa a missão 1');
  ASSERT (r->>'direta')::boolean AND (r->>'desfazivel')::boolean, 'o pausar não saiu direto: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.ordens_pendentes WHERE usada_em IS NULL AND NOT descartada AND COALESCE(campos->>'origem', '') <> 'projeto') = 0, 'a pendente ficou';
  -- O pode: o retomar espera.
  r := ml.guardar_ordem('retomar_missao', '{"missao_id": 1}', 'retoma a missão 1');
  ASSERT NOT (r->>'direta')::boolean AND r->>'comando' = 'retomar_missao', 'o retomar saiu direto: ' || r::text;
  -- O desfazer do pausar vira o retomar, com o pode.
  r := ml.guardar_ordem('desfazer', '{}', 'desfaz');
  ASSERT NOT (r->>'direta')::boolean AND r->>'comando' = 'retomar_missao' AND r->>'desfaz' = 'pausar_missao', 'o desfazer do pausar: ' || r::text;
  -- O desfazer de um item com contrário direto sai na hora.
  -- O número vai com o HMAC e o final, como o 17 manda (sem o HMAC, recusado: sql/191, S2).
  r := ml.guardar_ordem('nao_responder', jsonb_build_object('acao', 'incluir', 'numero', '47999990000', 'numero_hmac', repeat('e', 64), 'final', '0000'), 'não responde esse');
  ASSERT (r->>'direta')::boolean, 'o incluir não saiu direto: ' || r::text;
  r := ml.guardar_ordem('desfazer', '{}', 'desfaz');
  -- O contrário é o tirar (o número não entrou de fato aqui, que o 17 não rodou: o tirar responde que já está assim).
  ASSERT r->>'comando' = 'nao_responder' AND r->'campos'->>'acao' = 'tirar', 'o desfazer do incluir: ' || r::text;
  -- Sem contrário.
  r := ml.guardar_ordem('pedir_parecer', '{"missao_id": 1}', 'parecer');
  ASSERT (r->>'direta')::boolean AND NOT (r->>'desfazivel')::boolean, 'o parecer: ' || r::text;
  ASSERT ml.guardar_ordem('desfazer', '{}', 'desfaz')->>'motivo' = 'desfazer_sem_contrario', 'desfez o que não tem contrário';
  -- O esquecer sempre espera o pode.
  r := ml.guardar_ordem('esquecer', '{"numero": "47999990000"}', 'esquece esse');
  ASSERT NOT COALESCE((r->>'direta')::boolean, false), 'o esquecer saiu direto';
  -- O limite.
  DELETE FROM ml.ordens_diretas;
  FOR n IN 1..20 LOOP PERFORM ml.registrar_ordem_direta('pedir_parecer', '{"missao_id": 1}', 'parecer', 'whatsapp'); END LOOP;
  r := ml.guardar_ordem('pedir_parecer', '{"missao_id": 1}', 'parecer');
  ASSERT NOT (r->>'direta')::boolean AND (r->>'limite')::boolean, 'a 21ª não esperou: ' || r::text;
  -- A limpeza de todo dia leva o registro de mais de 30 dias.
  UPDATE ml.ordens_diretas SET feita_em = now() - interval '31 days';
  ASSERT (ml.limpar_diario()->>'ordens_diretas')::integer = 20, 'a limpeza de todo dia não tirou o registro';
  -- O touch point que a IA traduziu confere antes: o que não existe não registra.
  r := ml.guardar_ordem('mudar_touch_point', '{"acao": "ligar", "nome": "zz.nao_existe"}', 'liga isso');
  ASSERT r->>'motivo' LIKE 'touch_point_%' AND NOT COALESCE((r->>'ok')::boolean, true), 'o touch point inválido: ' || r::text;
  -- O touch point pelo nome: o rxsync.lead liga direto.
  UPDATE ml.touch_points SET ligado = false, construido = true WHERE nome = 'rxsync.lead';
  DELETE FROM ml.ordens_diretas;
  r := ml.pedir_mudar_touch_point('liga', 'rxsync.lead');
  ASSERT COALESCE((r->>'direta')::boolean, false) AND (SELECT ligado FROM ml.touch_points WHERE nome = 'rxsync.lead'), 'o liga do lead não saiu direto: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.ordens_diretas WHERE item = 'ligar_touch_point') = 1, 'o liga do lead não registrou';
  -- Ligar o que já está ligado: já está, sem registrar.
  r := ml.pedir_mudar_touch_point('liga', 'rxsync.lead');
  ASSERT r->>'motivo' = 'nada_muda' AND (SELECT count(*) FROM ml.ordens_diretas) = 1, 'o já ligado registrou: ' || r::text;
END
$t$;

-- Os consertos do revisor: o "já está assim", a ordem sem efeito, o pausar com retomar e encerrar, o nao_responder, a
-- missão sem envio e o "esquecer" que tira o registro (B1 e B2).
DO $t$
DECLARE r jsonb; pr bigint; ke bigint; n integer;
BEGIN
  DELETE FROM ml.ordens_diretas;
  UPDATE ml.touch_points SET ligado = true, construido = true WHERE nome = 'geral.ordens_diretas';
  UPDATE ml.estado_geral SET parado = false;
  INSERT INTO ml.missoes (papel, negocio, estado, objetivo, publico, em_nome_de, aprovar_antes)
  VALUES ('prospeccao', 'rxsync', 'pausada', 'Prospecção inventada do teste 190.', 'teste', 'RXSync', false) RETURNING id INTO pr;
  -- Já está assim: nada registra, nada espera o pode.
  r := ml.guardar_ordem('pausar_missao', jsonb_build_object('missao_id', pr), 'pausa a missão');
  ASSERT r->>'motivo' = 'ja_esta' AND (SELECT count(*) FROM ml.ordens_diretas) = 0, 'pausar a pausada: ' || r::text;
  r := ml.guardar_ordem('desligar_parar_tudo', '{}', 'pode voltar');
  ASSERT r->>'motivo' = 'ja_esta', 'desligar o parar tudo desligado: ' || r::text;
  INSERT INTO ml.nao_responder (numero_hmac, final_numero, rotulo) VALUES (repeat('b', 64), '1234', 'esquecido a pedido');
  r := ml.guardar_ordem('nao_responder', jsonb_build_object('acao', 'incluir', 'numero', '4799999' || '1234', 'numero_hmac', repeat('b', 64), 'final', '1234', 'rotulo', 'outro'), 'não responde esse');
  ASSERT r->>'motivo' = 'ja_esta' AND (SELECT rotulo FROM ml.nao_responder WHERE numero_hmac = repeat('b', 64)) = 'esquecido a pedido',
    'o número na lista mudou o rótulo ou registrou: ' || r::text;
  r := ml.guardar_ordem('nao_responder', jsonb_build_object('acao', 'tirar', 'numero', '4799999' || '4321', 'numero_hmac', repeat('c', 64), 'final', '4321'), 'tira esse');
  ASSERT r->>'motivo' = 'ja_esta', 'tirar o que não está na lista: ' || r::text;
  -- As variações de acao: o tirar que está na lista espera o pode.
  r := ml.guardar_ordem('nao_responder', jsonb_build_object('acao', 'tirar', 'numero', '4799999' || '1234', 'numero_hmac', repeat('b', 64), 'final', '1234'), 'tira esse');
  ASSERT NOT (r->>'direta')::boolean AND r->>'comando' = 'nao_responder', 'o tirar: ' || r::text;
  ASSERT ml.item_da_ordem('nao_responder', '{"acao": "INCLUIR"}') = 'nao_responder_incluir' AND ml.item_da_ordem('nao_responder', '{"acao": "x"}') IS NULL, 'a acao do nao_responder';
  -- O pausar com acao retomar e encerrar: o "pode" (o 17 manda como retomar_missao e encerrar_missao).
  r := ml.guardar_ordem('retomar_missao', jsonb_build_object('missao_id', pr), 'retoma');
  ASSERT NOT (r->>'direta')::boolean AND r->>'comando' = 'retomar_missao', 'o retomar: ' || r::text;
  r := ml.guardar_ordem('encerrar_missao', jsonb_build_object('missao_id', pr), 'encerra');
  ASSERT NOT (r->>'direta')::boolean AND r->>'comando' = 'encerrar_missao', 'o encerrar: ' || r::text;
  -- A missão sem envio é direta; com envio, o pode (seção 2.1).
  ASSERT ml.item_da_ordem('criar_missao', '{"briefing": {"aprovar_antes": true}}') = 'criar_missao_sem_envio', 'a sem envio';
  ASSERT ml.grupo_da_ordem('criar_missao_sem_envio', '{}') = 'direto' AND ml.grupo_da_ordem('criar_missao', '{}') = 'pode', 'os grupos da criar missão';
  ASSERT ml.item_da_ordem('criar_missao', '{"briefing": {"aprovar_antes": true, "tipo_lote": "recado"}}') = 'criar_missao', 'o recado é com envio';
  -- A ordem que rodou e não mudou nada fica sem efeito e não se desfaz.
  UPDATE ml.missoes SET estado = 'em_andamento' WHERE id = pr;
  r := ml.guardar_ordem('pausar_missao', jsonb_build_object('missao_id', pr), 'pausa a missão');
  ASSERT (r->>'direta')::boolean AND (r->>'desfazivel')::boolean, 'o pausar: ' || r::text;
  ASSERT NOT ml.anotar_ordem_direta(r->>'id', '{"feito": false}'), 'a que falhou ficou desfazível';
  ASSERT ml.desfazer_ultima_ordem()->>'motivo' = 'sem_efeito', 'desfez a que não mudou nada';
  r := ml.guardar_ordem('pedir_parecer', jsonb_build_object('missao_id', pr), 'parecer');
  ASSERT NOT ml.anotar_ordem_direta(r->>'id', '{"feito": true}'), 'o parecer não tem contrário';
  -- O esquecer tira o registro que cita a pessoa: pelo contato, pelo número embaralhado ou pelo nome.
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo, estado)
  VALUES (pr, 'empresa', 'Clínica Inventada 190', '5548977' || '190001', repeat('d', 64), 'pesquisa', 'teste', 'teste', true, 'contatado')
  RETURNING id INTO ke;
  DELETE FROM ml.ordens_diretas;
  INSERT INTO ml.ordens_diretas (item, campos, frase, de) VALUES
    ('atualizar_crm', '{"pessoa": "Clínica Inventada 190"}', 'a clínica fechou', 'whatsapp'),
    ('lembrete', '{"texto": "ligar"}', 'me lembra de ligar pra Clínica Inventada 190', 'whatsapp'),
    ('nao_responder_incluir', jsonb_build_object('numero_hmac', repeat('d', 64), 'final', '0001'), 'não responde', 'whatsapp'),
    ('esquecer', jsonb_build_object('contato_id', ke), 'esquece', 'whatsapp'),
    ('pedir_parecer', '{"missao_id": 1}', 'parecer', 'whatsapp');
  PERFORM ml.esquecer_contato(ke, false, false, NULL);
  ASSERT (SELECT count(*) FROM ml.ordens_diretas) = 1 AND (SELECT item FROM ml.ordens_diretas) = 'pedir_parecer',
    'o esquecer deixou registro que cita a pessoa ou tirou o que não cita';
END
$t$;
ROLLBACK;
