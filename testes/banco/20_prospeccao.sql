-- Teste: a prospecção no banco: o briefing, o roteiro com versões, as duas aberturas, os estados, o sem interesse, o ritmo e o nome da missão (DEC-101 a DEC-106). Dados inventados.
BEGIN;
CREATE TEMP TABLE h AS SELECT n, encode(sha256(convert_to('prosp' || n, 'UTF8')), 'hex') AS x FROM generate_series(1, 9) n;
DO $t$
DECLARE
  rot jsonb := '{"nicho": "arquitetos de interiores", "abertura_b": "Oi, aqui é a Maria Luísa, da Empresa Exemplo. Posso te mandar uma ideia rápida?", "objecoes": "Já tenho fornecedor, responder que a ideia é complementar.", "quando_chamar": "Quando pedir proposta ou visita.", "pesquisa": "Fontes inventadas para o teste."}';
  b jsonb;
  r jsonb; m bigint; m2 bigint; ks bigint[]; k bigint; e bigint; msg bigint; i int; vs jsonb;
  contatos jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  -- O negócio da prospecção precisa do manual (DEC-164).
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  contatos := (SELECT jsonb_agg(jsonb_build_object('tipo','empresa','nome','Empresa ' || n,'numero','11 3456-78' || lpad(n::text, 2, '0'),
                 'numero_hmac', x,'origem','pesquisa','origem_detalhe','busca de teste','base_legal','legítimo interesse')) FROM h WHERE n <= 4);
  b := jsonb_build_object('papel','prospeccao','negocio','Exemplo','objetivo','Prospecção de arquitetos','publico','arquitetos',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', rot, 'ritmo_prospeccao', '{"por_dia": 2, "intervalo_min": 1}'::jsonb);

  -- O briefing da prospecção: o negócio, o nicho e o ritmo que vale.
  ASSERT ml.comando_criar_missao(b - 'negocio', contatos, 'Oi, abertura A. Se não quiser receber mais, é só me dizer.')->>'motivo' = 'briefing_incompleto', 'sem negócio passou';
  ASSERT ml.comando_criar_missao(b || '{"negocio": "Negócio Ç"}', contatos, 'Oi, abertura A. Se não quiser receber mais, é só me dizer.')->>'motivo' = 'negocio_invalido', 'negócio com acento passou';
  ASSERT ml.comando_criar_missao(b || '{"ritmo_prospeccao": {"por_dia": 0}}', contatos, 'Oi, abertura A. Se não quiser receber mais, é só me dizer.')->>'motivo' = 'ritmo_invalido', 'ritmo inválido passou';
  -- A abertura não precisa dizer como sair (DEC-177): a conferência saiu.
  ASSERT to_regprocedure('ml.tem_saida(text)') IS NULL, 'a conferência da saída continua no banco';
  ASSERT ml.comando_criar_missao(b, '{"tipo": "empresa"}', 'Oi. Se não quiser receber mais, é só me dizer.')->>'motivo' = 'sem_contatos', 'contatos fora de lista deu erro';
  ASSERT ml.comando_criar_missao(b || '{"papel": "vendas"}', contatos, 'Oi, abertura A. Se não quiser receber mais, é só me dizer.')->>'motivo' = 'papel_invalido', 'papel inválido passou';
  r := ml.comando_criar_missao(b, contatos, 'Oi, abertura A, sem dizer como sair.');
  ASSERT (r->>'ok')::boolean, 'a prospecção sem a saída na abertura não foi criada: ' || r::text;
  m := (r->>'missao_id')::bigint;
  -- O Jean entra no "pode dizer" da prospecção nova, como ela o apresenta (DEC-130): "isso eu levo ao Jean" não fica retido.
  ASSERT (SELECT 'o Jean, que cuida pessoalmente da implantação' = ANY (pode_dizer) FROM ml.missoes WHERE id = m), 'o Jean fora do pode dizer da prospecção';
  ASSERT (ml.conferir_saida('isso eu levo ao Jean', m, '{}')->>'ok')::boolean, 'a mensagem que cita o Jean ficou retida na prospecção';
  ASSERT (SELECT papel = 'prospeccao' AND negocio = 'exemplo' AND roteiro_id IS NOT NULL FROM ml.missoes WHERE id = m), 'a missão sem o papel, o negócio ou o roteiro';
  ASSERT (SELECT versao FROM ml.roteiros WHERE id = (SELECT roteiro_id FROM ml.missoes WHERE id = m)) = 1, 'o roteiro não nasceu na versão 1';
  -- As duas aberturas: metade recebe a B, e cada contato guarda a versão.
  ASSERT (SELECT count(*) FROM ml.contatos WHERE missao_id = m AND versao = 'b') = 2
     AND (SELECT count(*) FROM ml.contatos WHERE missao_id = m AND versao = 'a') = 2, 'as versões não se dividiram';
  ASSERT (SELECT count(*) FROM ml.mensagens x JOIN ml.contatos kk ON kk.id = x.contato_id
          WHERE kk.missao_id = m AND kk.versao = 'b' AND x.texto LIKE 'Oi, aqui é a Maria, da Empresa%') = 2, 'a abertura B (só com "Maria", DEC-484) não foi a quem tem a versão B';
  ks := ARRAY(SELECT id FROM ml.contatos WHERE missao_id = m ORDER BY id);

  -- O ritmo: uma mensagem a frio por prospecção em cada rodada; duas por dia.
  ASSERT (SELECT count(*) FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.acao = 'enviar') = 1, 'saiu mais de uma a frio na rodada';
  UPDATE ml.mensagens x SET estado = 'enviada', enviada_em = now() - interval '2 minutes' FROM ml.contatos kk
  WHERE kk.id = x.contato_id AND kk.missao_id = m AND x.enviando_em IS NOT NULL;
  UPDATE ml.mensagens x SET tentou_em = NULL FROM ml.contatos kk WHERE kk.id = x.contato_id AND kk.missao_id = m AND x.estado = 'na_fila';
  ASSERT (SELECT count(*) FROM ml.fila_para_enviar(5, ARRAY['', '']) f WHERE f.acao = 'enviar') = 1, 'a segunda do dia não saiu';
  UPDATE ml.mensagens x SET estado = 'enviada', enviada_em = now() - interval '2 minutes' FROM ml.contatos kk
  WHERE kk.id = x.contato_id AND kk.missao_id = m AND x.enviando_em IS NOT NULL AND x.estado = 'na_fila';
  SELECT x.id INTO msg FROM ml.mensagens x JOIN ml.contatos kk ON kk.id = x.contato_id WHERE kk.missao_id = m AND x.estado = 'na_fila' LIMIT 1;
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'limite_do_dia', 'passou do limite do dia: ' || ml.liberar_envio(msg)::text;
  -- O intervalo e o parar.
  UPDATE ml.missoes SET ritmo_prospeccao = '{"intervalo_min": 30}' WHERE id = m;
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'intervalo', 'não esperou o intervalo';
  UPDATE ml.missoes SET ritmo_prospeccao = '{"parar_em": "2020-01-01"}' WHERE id = m;
  ASSERT ml.liberar_envio(msg)->>'motivo' = 'ritmo_parou', 'não parou na data';
  ASSERT ml.ritmo_parou(m), 'o ritmo parado não aparece';
  UPDATE ml.missoes SET ritmo_prospeccao = NULL WHERE id = m;
  ASSERT (ml.liberar_envio(msg)->>'liberar')::boolean, 'sem ritmo, não saiu';

  -- A resposta fixa de "pessoa ou robô" fala do negócio.
  r := ml.receber_mensagem((SELECT x FROM h WHERE n = 1), (SELECT x FROM h WHERE n = 1), false, 'Você é um robô?', 'texto', '{}');
  ASSERT (SELECT texto FROM ml.mensagens WHERE contato_id = ks[1] AND tipo = 'fixa' ORDER BY id DESC LIMIT 1)
         LIKE 'Sou uma assistente virtual, uma IA, e falo em nome da Empresa Exemplo.%', 'a resposta fixa não falou do negócio';
  -- Os estados: interessado, lead (avisa o Jean, e a IA não rebaixa), sem interesse.
  e := (SELECT max(id) FROM ml.mensagens WHERE contato_id = ks[1] AND direcao = 'entrada');
  r := ml.gravar_resposta(e, ks[1], 'Que bom! Te conto mais.', NULL, NULL, NULL, 'interessado');
  ASSERT (SELECT estado FROM ml.contatos WHERE id = ks[1]) = 'interessado', 'não ficou interessado';
  ASSERT ml.gravar_resposta(e, ks[1], '', NULL, NULL, NULL, 'proposta_recebida') IS NOT NULL
     AND (SELECT estado FROM ml.contatos WHERE id = ks[1]) = 'interessado', 'aceitou um estado do orçamento na prospecção';
  r := ml.gravar_resposta(e, ks[1], 'Combinado, vou avisar o responsável.', NULL, NULL, NULL, 'lead');
  ASSERT r->>'aviso' = 'lead' AND (SELECT estado FROM ml.contatos WHERE id = ks[1]) = 'lead', 'o lead não avisou: ' || r::text;
  PERFORM ml.gravar_resposta(e, ks[1], '', NULL, NULL, NULL, 'respondeu');
  ASSERT (SELECT estado FROM ml.contatos WHERE id = ks[1]) = 'lead', 'a IA rebaixou o lead';
  r := ml.receber_mensagem((SELECT x FROM h WHERE n = 2), (SELECT x FROM h WHERE n = 2), false, 'Agora não, obrigado', 'texto', '{}');
  e := (SELECT max(id) FROM ml.mensagens WHERE contato_id = ks[2] AND direcao = 'entrada');
  PERFORM ml.gravar_resposta(e, ks[2], 'Tudo bem, obrigada.', NULL, NULL, NULL, 'sem_interesse');
  ASSERT EXISTS (SELECT 1 FROM ml.sem_interesse WHERE numero_hmac = (SELECT x FROM h WHERE n = 2) AND negocio = 'exemplo'), 'o sem interesse não foi anotado';
  -- A rodada nova: o texto do Jean para todos, as versões não mudam, e quem disse não fica de fora.
  ASSERT (ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'retomada'),
          jsonb_build_array(jsonb_build_object('contato_id', ks[2]), jsonb_build_object('contato_id', ks[3])), 'Oi de novo, tudo bem por aí?')
          ->'recusas') @> '[{"posicao": 0, "motivo": "sem_interesse_recente"}]', 'a rodada nova foi para quem disse não';
  SELECT to_jsonb(array_agg(versao ORDER BY id)) INTO vs FROM ml.contatos WHERE missao_id = m;
  r := ml.comando_criar_missao(jsonb_build_object('origem', m, 'tipo_lote', 'retomada', 'roteiro', rot),
         jsonb_build_array(jsonb_build_object('contato_id', ks[3]), jsonb_build_object('contato_id', ks[4])), 'Oi de novo, tudo bem por aí?');
  ASSERT (r->>'ok')::boolean, 'a rodada nova foi recusada: ' || r::text;
  ASSERT (SELECT bool_and(texto = 'Oi de novo, tudo bem por aí?') FROM ml.mensagens WHERE lote_id = (r->>'lote_id')::bigint), 'a rodada nova trocou o texto do Jean';
  ASSERT (SELECT to_jsonb(array_agg(versao ORDER BY id)) FROM ml.contatos WHERE missao_id = m) = vs, 'a rodada nova mudou as versões';
  ASSERT (SELECT versao FROM ml.roteiros WHERE id = (SELECT roteiro_id FROM ml.missoes WHERE id = m)) = 1, 'a rodada nova mudou o roteiro';
  -- Quem mudou de ideia sai da lista do não.
  PERFORM ml.gravar_resposta(e, ks[2], 'Que bom.', NULL, NULL, NULL, 'interessado');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.sem_interesse WHERE numero_hmac = (SELECT x FROM h WHERE n = 2)), 'quem mudou de ideia ficou na lista do não';
  PERFORM ml.gravar_resposta(e, ks[2], 'Tudo bem.', NULL, NULL, NULL, 'sem_interesse');
  -- Sem lembrete na prospecção.
  ASSERT NOT EXISTS (SELECT 1 FROM ml.contatos_para_lembrar() x JOIN ml.contatos kk ON kk.id = x.contato_id WHERE kk.missao_id = m), 'lembrete na prospecção';
  -- Os números por versão.
  ASSERT (ml.numeros_da_prospeccao(m)->'a'->>'leads')::int + (ml.numeros_da_prospeccao(m)->'b'->>'leads')::int = 1, 'os números sem o lead: ' || ml.numeros_da_prospeccao(m)::text;
  -- O lead segue a preferência de aviso da missão.
  UPDATE ml.avisos_preferencias SET preferencia = 'não me avise' WHERE missao_id = m;
  ASSERT NOT ml.aviso_vai_agora('lead', m), 'o lead passou do "não me avise"';

  -- Quem disse não ao negócio não entra noutra prospecção dele por 6 meses; o roteiro igual é a mesma versão, o mudado é a seguinte.
  UPDATE ml.contatos SET ativo = false WHERE missao_id = m;
  -- A conversa da primeira é de mais de 6 meses atrás: quem conversou nela pode entrar de novo (DEC-181).
  UPDATE ml.mensagens SET criada_em = now() - interval '7 months', enviada_em = CASE WHEN enviada_em IS NOT NULL THEN now() - interval '7 months' END
  WHERE contato_id IN (SELECT id FROM ml.contatos WHERE missao_id = m);
  UPDATE ml.relacoes SET ultima_conversa_em = now() - interval '7 months';
  r := ml.comando_criar_missao(b, contatos, 'Oi, abertura A, sem dizer como sair.');
  ASSERT r->>'motivo' = 'contato_recusado' AND r->'recusas' @> '[{"posicao": 1, "motivo": "sem_interesse_recente"}]', 'quem disse não voltou: ' || r::text;
  -- Quem já recebeu mensagem a frio de uma lista não recebe outra de uma lista (DEC-391); nomeado pelo Jean, entra (DEC-342).
  r := ml.comando_criar_missao(b, contatos - 1, 'Oi, abertura A, sem dizer como sair.');
  ASSERT r->>'motivo' = 'contato_recusado' AND r->'recusas' @> '[{"posicao": 0, "motivo": "ja_recebeu_a_frio"}]', 'a lista chamou de novo quem recebeu a frio: ' || r::text;
  contatos := (SELECT jsonb_agg(c || '{"origem": "indicacao_jean", "origem_detalhe": "o Jean passou"}'::jsonb ORDER BY o) FROM jsonb_array_elements(contatos) WITH ORDINALITY x(c, o));
  r := ml.comando_criar_missao(b, contatos - 1, 'Oi, abertura A, sem dizer como sair.');
  ASSERT (r->>'ok')::boolean, 'a segunda prospecção não foi criada: ' || r::text;
  m2 := (r->>'missao_id')::bigint;
  ASSERT (SELECT roteiro_id FROM ml.missoes WHERE id = m2) = (SELECT roteiro_id FROM ml.missoes WHERE id = m), 'o roteiro igual virou outra versão';
  UPDATE ml.contatos SET ativo = false WHERE missao_id = m2;
  r := ml.comando_criar_missao(b, contatos - 1, 'Oi, abertura A melhorada. Se não quiser receber mais, é só me dizer.');
  ASSERT (SELECT versao FROM ml.roteiros WHERE id = (SELECT roteiro_id FROM ml.missoes WHERE id = (r->>'missao_id')::bigint)) = 2, 'o roteiro mudado não virou a versão 2';

  -- O nome da missão: o apelido, ou "a missão de" e o começo do objetivo.
  ASSERT ml.nome_da_missao(m) = 'a missão de prospecção de arquitetos', 'o nome: ' || ml.nome_da_missao(m);
  UPDATE ml.missoes SET apelido = 'a prospecção dos arquitetos' WHERE id = m;
  ASSERT ml.nome_da_missao(m) = 'a prospecção dos arquitetos', 'o apelido não valeu';
  ASSERT ml.ler_estado()->'missoes'->0 ? 'nome', 'a Ler estado sem o nome';

  -- O 41 não pede parecer de prospecção.
  UPDATE ml.missoes SET prazo_decisao = (now() AT TIME ZONE 'America/Sao_Paulo')::date - 1 WHERE id = m2;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.vigiar_prazos() v WHERE v.missao_id = m2), 'o 41 pediu parecer de prospecção';
END
$t$;
ROLLBACK;
