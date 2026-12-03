-- Teste: o comando "atualizar o CRM" (o 60, DEC-185, trava 53). Acha a pessoa pelo nome, pelo final e pelo negócio; com
-- nenhuma ou várias, não grava e devolve as achadas; nunca cria pessoa. A etapa do Jean (o ganho, a perda com motivo, a
-- proposta que começa o retorno, o "agora não" com data, a reunião com data), o próximo passo, a nota (até 5, sem dado
-- sensível), parar e voltar os retornos de uma pessoa, pausar e voltar todos, a mesma empresa, a linha do tempo e o
-- registro do comando. Nenhuma mensagem sai. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; k2 bigint; k3 bigint; rel bigint; rel2 bigint; x record; n int; msgs int;
  h1 text := encode(sha256('c60a'::bytea), 'hex'); h2 text := encode(sha256('c60b'::bytea), 'hex');
  h3 text := encode(sha256('c60c'::bytea), 'hex');
  b jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"inicio":"00:00","fim":"23:59"}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 0}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Aurora Centro','numero','11 3456-' || '0951','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Aurora Norte','numero','11 3456-' || '0952','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Estúdio Brisa','numero','11 3456-' || '0953','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k3 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id IN (k, k2, k3) AND direcao = 'saida';
  PERFORM ml.receber_mensagem(h1, h1, false, 'Pode me contar mais?', 'texto', '{}');
  PERFORM ml.receber_mensagem(h2, h2, false, 'Interessante', 'texto', '{}');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id IN (k, k2);
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k;
  rel := (SELECT r2.id FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k);
  rel2 := (SELECT r2.id FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k2);
  ASSERT rel IS NOT NULL AND rel2 IS NOT NULL, 'as relações não nasceram';
  msgs := (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida');
  n := (SELECT count(*) FROM ml.pessoas);

  -- Ação fora da lista.
  r := ml.comando_atualizar_crm('{"acao": "mandar_mensagem", "pessoa": "Aurora"}');
  ASSERT r->>'motivo' = 'acao_invalida', 'ação fora da lista: ' || r::text;

  -- Duas pessoas com o nome: não grava, devolve as duas, sem número inteiro.
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "aurora", "etapa": "ganho"}');
  ASSERT r->>'motivo' = 'qual_pessoa' AND jsonb_array_length(r->'candidatos') = 2, 'duas com o mesmo nome: ' || r::text;
  ASSERT (r->'candidatos'->0->>'final') ~ '^[0-9]{4}$', 'o candidato sem o final';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE id IN (rel, rel2) AND etapa = 'ganho'), 'gravou sem saber qual';
  -- Nenhuma: não cria pessoa.
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Padaria Inventada", "etapa": "ganho"}');
  ASSERT r->>'motivo' = 'pessoa_nao_achada' AND (SELECT count(*) FROM ml.pessoas) = n, 'criou pessoa ou achou quem não existe: ' || r::text;
  -- Nome curto demais sem final: nenhuma.
  r := ml.comando_atualizar_crm('{"acao": "nota", "pessoa": "a", "nota": "teste"}');
  ASSERT r->>'motivo' = 'pessoa_nao_achada', 'nome de uma letra achou alguém: ' || r::text;

  -- Pelo nome e o final: uma só. O ganho fecha o acompanhamento, pelo Jean.
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Aurora", "final": "0951", "etapa": "ganho"}');
  ASSERT (r->>'ok')::boolean AND r->>'etapa' = 'ganho', 'o ganho: ' || r::text;
  SELECT * INTO x FROM ml.relacoes WHERE id = rel;
  ASSERT x.etapa = 'ganho' AND x.etapa_por = 'jean' AND NOT x.aberta AND x.fim = 'ganho' AND x.retorno_em IS NULL, 'o ganho na relação: ' || row_to_json(x)::text;
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel AND quem = 'jean' AND tipo = 'jean_contou' AND texto = 'O Jean contou: fechou'), 'a linha do tempo do ganho';
  ASSERT EXISTS (SELECT 1 FROM ml.comandos WHERE comando = 'atualizar_crm' AND feito), 'o comando não foi registrado';
  -- A conversa não desfaz o ganho do Jean (trava 51).
  PERFORM ml.mover_etapa_pela_conversa(k, 'sem_interesse');
  ASSERT (SELECT etapa FROM ml.relacoes WHERE id = rel) = 'ganho', 'a conversa mexeu no ganho do Jean';

  -- Pelo id que o Jean escolheu.
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'etapa', 'pessoa_id', (SELECT pessoa_id FROM ml.relacoes WHERE id = rel2), 'etapa', 'perdido', 'motivo', 'preco'));
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT (r->>'ok')::boolean AND x.etapa = 'perdido' AND x.motivo_perda = 'preco' AND x.etapa_por = 'jean' AND NOT x.aberta, 'a perda com motivo: ' || row_to_json(x)::text;
  -- Motivo fora da lista vira "outro".
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'etapa', 'pessoa_id', x.pessoa_id, 'etapa', 'perdido', 'motivo', 'achou feio'));
  ASSERT (SELECT motivo_perda FROM ml.relacoes WHERE id = rel2) = 'outro', 'o motivo fora da lista';

  -- A proposta enviada começa a contagem do retorno dela (DEC-186): 3 dias úteis a partir de agora.
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Aurora Norte", "etapa": "proposta_enviada"}');
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT (r->>'ok')::boolean AND x.aberta AND x.retornos_feitos = 0 AND x.retorno_base_em >= now() - interval '1 minute'
     AND x.retorno_em = ml.somar_dias_uteis(x.retorno_base_em, 3), 'a proposta: ' || row_to_json(x)::text;
  -- O "agora não" com data: volta na data; data além de 5 meses é recusada.
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'etapa', 'pessoa', 'Aurora Norte', 'etapa', 'agora_nao', 'data', to_char(now() + interval '200 days', 'YYYY-MM-DD')));
  ASSERT r->>'motivo' = 'data_invalida', 'a data longe demais: ' || r::text;
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'etapa', 'pessoa', 'Aurora Norte', 'etapa', 'agora_nao', 'data', to_char(now() + interval '60 days', 'YYYY-MM-DD')));
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT (r->>'ok')::boolean AND x.aberta AND x.volta_em = (now() + interval '60 days')::date
     AND x.retorno_em = ((x.volta_em + time '10:00') AT TIME ZONE 'America/Sao_Paulo'), 'o agora não com data: ' || row_to_json(x)::text;
  -- A reunião marcada com dia e hora.
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'etapa', 'pessoa', 'Aurora Norte', 'etapa', 'reuniao_marcada',
         'data', to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 40, 'YYYY-MM-DD') || ' 15:00'));
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT (r->>'ok')::boolean AND x.reuniao_em = (((now() AT TIME ZONE 'America/Sao_Paulo')::date + 40 + time '15:00') AT TIME ZONE 'America/Sao_Paulo')
     AND x.fim = 'reuniao_marcada' AND NOT x.aberta, 'a reunião: ' || row_to_json(x)::text;
  ASSERT r->>'data' = to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 40, 'YYYY-MM-DD'), 'a data da reunião não voltou: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.atividades WHERE relacao_id = rel2
                 AND texto = 'O Jean contou: reunião marcada, ' || to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 40, 'DD/MM')), 'a linha do tempo da reunião';
  -- A data que não vale, ou a reunião no passado, não somem caladas (a revisão): recusa, e nada muda.
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Aurora Norte", "etapa": "agora_nao", "data": "fevereiro"}');
  ASSERT r->>'motivo' = 'data_invalida' AND (SELECT etapa FROM ml.relacoes WHERE id = rel2) = 'reuniao_marcada', 'a data em palavras virou agora não sem data: ' || r::text;
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Aurora Norte", "etapa": "agora_nao", "data": "2027-02-30"}');
  ASSERT r->>'motivo' = 'data_invalida', 'o dia que não existe: ' || r::text;
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Aurora Norte", "etapa": "reuniao_marcada", "data": "2020-01-01 10:00"}');
  ASSERT r->>'motivo' = 'data_invalida', 'a reunião no passado: ' || r::text;
  r := ml.comando_atualizar_crm('{"acao": "proximo_passo", "pessoa": "Aurora Norte", "passo": "ligar", "data": "amanhã"}');
  ASSERT r->>'motivo' = 'data_invalida', 'o passo com a data em palavras: ' || r::text;
  -- Etapa fora da lista.
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Aurora Norte", "etapa": "fechou_quase"}');
  ASSERT r->>'motivo' = 'etapa_invalida', 'etapa fora da lista: ' || r::text;

  -- O próximo passo, com a data.
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'proximo_passo', 'pessoa', 'Aurora Norte', 'passo', 'mandar a proposta revisada',
         'data', to_char((now() AT TIME ZONE 'America/Sao_Paulo')::date + 10, 'YYYY-MM-DD')));
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT (r->>'ok')::boolean AND x.proximo_passo = 'mandar a proposta revisada' AND x.proximo_passo_em = (now() AT TIME ZONE 'America/Sao_Paulo')::date + 10, 'o próximo passo: ' || row_to_json(x)::text;

  -- As notas: sem dado sensível, até 120 letras, só as 5 mais novas, sem repetir.
  r := ml.comando_atualizar_crm('{"acao": "nota", "pessoa": "Brisa", "nota": "quem decide é o sócio"}');
  ASSERT r->>'motivo' = 'sem_relacao' OR (r->>'ok')::boolean, 'a nota de quem só recebeu a abertura: ' || r::text;
  r := ml.comando_atualizar_crm('{"acao": "nota", "pessoa": "Aurora Norte", "nota": "quem decide é o sócio"}');
  ASSERT (r->>'ok')::boolean, 'a nota: ' || r::text;
  r := ml.comando_atualizar_crm('{"acao": "nota", "pessoa": "Aurora Norte", "nota": "o dono está com depressão"}');
  ASSERT r->>'motivo' = 'nota_sensivel', 'a nota sensível passou: ' || r::text;
  r := ml.comando_atualizar_crm('{"acao": "nota", "pessoa": "Aurora Norte", "nota": "a igreja do bairro é cliente"}');
  ASSERT r->>'motivo' = 'nota_sensivel', 'a nota sensível passou: ' || r::text;
  r := ml.comando_atualizar_crm('{"acao": "nota", "pessoa": "Aurora Norte", "nota": "o transporte das peças é por conta deles"}');
  ASSERT (r->>'ok')::boolean, 'transporte não é dado sensível: ' || r::text;
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'nota', 'pessoa', 'Aurora Norte', 'nota', repeat('a', 121)));
  ASSERT r->>'motivo' = 'nota_longa', 'a nota longa passou: ' || r::text;
  FOR i IN 1..5 LOOP
    r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'nota', 'pessoa', 'Aurora Norte', 'nota', 'nota de teste ' || i));
  END LOOP;
  n := (SELECT count(*) FROM ml.atividades WHERE pessoa_id = x.pessoa_id);
  r := ml.comando_atualizar_crm('{"acao": "nota", "pessoa": "Aurora Norte", "nota": "nota de teste 5"}');
  ASSERT (r->>'ok')::boolean AND (r->>'ja_era')::boolean AND (SELECT count(*) FROM ml.atividades WHERE pessoa_id = x.pessoa_id) = n,
    'a nota repetida gravou de novo na linha do tempo: ' || r::text;
  -- Os nomes de negócio não são dado sensível (a revisão): a clínica de psicologia, o plano de saúde, o síndico.
  ASSERT NOT ml.nota_sensivel('é uma clínica de psicologia') AND NOT ml.nota_sensivel('aceita plano de saúde')
     AND NOT ml.nota_sensivel('quem decide é o síndico do prédio'), 'nome de negócio recusado como sensível';
  ASSERT ml.nota_sensivel('o dono fez uma cirurgia') AND ml.nota_sensivel('está no hospital') AND ml.nota_sensivel('vota no PT'),
    'palavra sensível passou';
  ASSERT (SELECT count(*) FROM ml.notas_pessoa WHERE pessoa_id = x.pessoa_id) = 5, 'mais de 5 notas, ou repetida';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.notas_pessoa WHERE pessoa_id = x.pessoa_id AND texto = 'quem decide é o sócio'), 'a mais antiga não saiu';

  -- Parar e voltar os retornos de uma pessoa (sem bloquear o número).
  PERFORM ml.receber_mensagem(h3, h3, false, 'Me conta mais', 'texto', '{}');
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k3;
  r := ml.comando_atualizar_crm('{"acao": "parar_retornos", "pessoa": "Brisa"}');
  ASSERT (r->>'ok')::boolean AND (SELECT bool_and(retornos_parados) FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k3), 'parar os retornos: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h3), 'parar os retornos bloqueou o número';
  r := ml.comando_atualizar_crm('{"acao": "voltar_retornos", "pessoa": "Brisa"}');
  ASSERT (r->>'ok')::boolean AND NOT (SELECT bool_or(retornos_parados) FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k3), 'voltar os retornos';

  -- Pausar e voltar todos.
  r := ml.comando_atualizar_crm('{"acao": "pausar_todos"}');
  ASSERT (r->>'ok')::boolean AND (SELECT retornos_pausados FROM ml.estado_geral WHERE id), 'pausar todos';
  r := ml.comando_atualizar_crm('{"acao": "voltar_todos"}');
  ASSERT (r->>'ok')::boolean AND NOT (SELECT retornos_pausados FROM ml.estado_geral WHERE id), 'voltar todos';

  -- A mesma empresa: as duas Auroras numa empresa só; de novo, "já era".
  r := ml.comando_atualizar_crm('{"acao": "mesma_empresa", "pessoa": "Aurora", "final": "0951", "outra": "Aurora Norte", "empresa": "Rede Aurora"}');
  ASSERT (r->>'ok')::boolean, 'a mesma empresa: ' || r::text;
  ASSERT (SELECT count(DISTINCT empresa_id) FROM ml.pessoas p JOIN ml.contatos c ON c.pessoa_id = p.id WHERE c.id IN (k, k2)) = 1
     AND (SELECT e.nome FROM ml.empresas e JOIN ml.pessoas p ON p.empresa_id = e.id JOIN ml.contatos c ON c.pessoa_id = p.id WHERE c.id = k) = 'Rede Aurora', 'as duas não ficaram na mesma empresa';
  r := ml.comando_atualizar_crm('{"acao": "mesma_empresa", "pessoa": "Aurora Centro", "outra": "Aurora Norte"}');
  ASSERT (r->>'ok')::boolean AND (r->>'ja_era')::boolean, 'a mesma empresa de novo: ' || r::text;
  -- A outra que não existe.
  r := ml.comando_atualizar_crm('{"acao": "mesma_empresa", "pessoa": "Aurora Centro", "outra": "Padaria Inventada"}');
  ASSERT r->>'motivo' = 'outra_nao_achada', 'a outra inventada: ' || r::text;

  -- Negócio que não existe.
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Brisa", "negocio": "padaria", "etapa": "lead"}');
  ASSERT r->>'motivo' = 'negocio_invalido', 'negócio que não existe: ' || r::text;

  -- Um pedaço de palavra não acha ninguém ("Isa" não é a "Brisa"); o começo de uma palavra acha, mas não grava: ela
  -- pergunta qual, mesmo com uma só (a revisão).
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Isa", "etapa": "lead"}');
  ASSERT r->>'motivo' = 'pessoa_nao_achada', 'o pedaço de palavra achou alguém: ' || r::text;
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Bris", "etapa": "lead"}');
  ASSERT r->>'motivo' = 'qual_pessoa' AND jsonb_array_length(r->'candidatos') = 1, 'o começo do nome gravou sem perguntar: ' || r::text;
  ASSERT (SELECT etapa FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k3) = 'interessado', 'o começo do nome mudou a etapa';

  -- Reabrir uma relação parada recomeça a contagem: nenhum retorno nem fim sai na hora (a revisão; trava 53).
  UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'sem_resposta', etapa_por = 'ela', fim = 'fim_dos_retornos', aberta = false,
    retorno_base_em = now() - interval '40 days', retornos_feitos = 2, ultimo_retorno_em = now() - interval '30 days', retorno_em = NULL,
    ultima_conversa_em = now() - interval '40 days'
  WHERE id = rel2;
  r := ml.comando_atualizar_crm('{"acao": "etapa", "pessoa": "Aurora Norte", "etapa": "lead"}');
  SELECT * INTO x FROM ml.relacoes WHERE id = rel2;
  ASSERT (r->>'ok')::boolean AND x.aberta AND x.retornos_feitos = 0 AND x.retorno_em > now(), 'reabrir deixou o retorno vencido: ' || row_to_json(x)::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.retornos_a_fazer(10) f WHERE f.relacao_id = rel2), 'reabrir fez um retorno ou o fim sair na hora';

  -- Nenhuma mensagem saiu nem foi à fila por causa do comando.
  ASSERT (SELECT count(*) FROM ml.mensagens WHERE direcao = 'saida') = msgs, 'o comando pôs mensagem na fila';
END
$t$;
ROLLBACK;
