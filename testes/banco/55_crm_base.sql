-- Teste: a base do CRM (DEC-180 a DEC-192). O mesmo número é a mesma pessoa em todas as missões e na secretária (o caso
-- da madeireira que virou contato novo da secretária); o grupo e o bloqueado sem pessoa; a etapa nasce no interessado e
-- só anda para a frente; o que o Jean decidiu não muda pela conversa; a cotação do fornecedor no histórico; a última
-- conversa; o "pare" e o "esquecer" apagam o CRM; a prospecção nova sem quem conversou nos 6 meses e sem a mesma
-- empresa; o tipo do negócio novo; a limpeza dos 6 meses. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; s bigint; p bigint; k bigint; k2 bigint; ks bigint; e bigint; rel bigint; b_id bigint; itens jsonb;
  h  text := encode(sha256('crm1'::bytea), 'hex'); h2 text := encode(sha256('crm2'::bytea), 'hex');
  h3 text := encode(sha256('crm3'::bytea), 'hex'); h4 text := encode(sha256('crm4'::bytea), 'hex');
  h5 text := encode(sha256('crm5'::bytea), 'hex'); h6 text := encode(sha256('crm6'::bytea), 'hex');
  hg text := encode(sha256('crmg'::bytea), 'hex');
  b jsonb;
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('orcamento', 'manual', repeat('a', 40)), ('secretaria', 'manual', repeat('a', 40))
  ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));

  -- O domínio do site: sem www nem caminho; rede social e link não identificam a empresa.
  ASSERT ml.dominio_do_site('https://www.estudio-exemplo.com.br/contato') = 'estudio-exemplo.com.br', 'o domínio do site';
  ASSERT ml.dominio_do_site('https://instagram.com/estudio') IS NULL AND ml.dominio_do_site('linktr.ee/x') IS NULL, 'rede social virou empresa';
  ASSERT EXISTS (SELECT 1 FROM ml.tipos_crm WHERE chave = 'fornecedor' AND NOT funil AND NOT retornos AND NOT fica_de_fora), 'sem o tipo fornecedor';

  -- Um orçamento: o fornecedor e o grupo.
  r := ml.criar_missao('{"objetivo":"Orçamento de madeira","publico":"p","em_nome_de":"o Jean","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Madeireira de teste','numero','11 3456-' || '0911','numero_hmac',h,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')));
  ASSERT (r->>'ok')::boolean, 'o orçamento não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h);
  p := (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  ASSERT p IS NOT NULL AND (SELECT numero_hmac FROM ml.pessoas WHERE id = p) = h, 'o contato entrou sem a pessoa';
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal, ativo)
  VALUES (m, 'grupo', 'Grupo de teste', '120363000000000001@g.us', hg, 'convite_jean', 'teste', 'teste', false);
  ASSERT (SELECT pessoa_id FROM ml.contatos WHERE missao_id = m AND numero_hmac = hg) IS NULL, 'o grupo virou pessoa';
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = hg), 'o grupo virou pessoa';
  -- A conversa: a dela que saiu e a dele anotam a última conversa.
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado, enviada_em, criada_em)
  VALUES (k, h, 'saida', 'Oi, vocês têm pinus?', 'texto', 'enviada', now() - interval '2 days', now() - interval '2 days');
  ASSERT (SELECT ultima_conversa_em::date FROM ml.pessoas WHERE id = p) = (now() - interval '2 days')::date, 'a saída não anotou a conversa';
  PERFORM ml.receber_mensagem(h, h, false, 'Temos sim', 'texto', '{}');
  ASSERT (SELECT ultima_conversa_em > now() - interval '1 minute' FROM ml.pessoas WHERE id = p), 'a entrada não anotou a conversa';
  -- A cotação vai para o histórico do fornecedor, uma vez por valor, sem etapa.
  INSERT INTO ml.campos_extraidos (contato_id, preco, frete) VALUES (k, 1500, 'incluso');
  UPDATE ml.campos_extraidos SET condicoes = 'à vista' WHERE contato_id = k;
  rel := (SELECT id FROM ml.relacoes WHERE pessoa_id = p AND tipo = 'fornecedor');
  ASSERT rel IS NOT NULL AND (SELECT etapa FROM ml.relacoes WHERE id = rel) IS NULL, 'a relação de fornecedor não nasceu, ou com etapa';
  ASSERT (SELECT count(*) FROM ml.atividades WHERE relacao_id = rel AND tipo = 'cotou') = 1, 'a cotação não entrou uma vez só';
  ASSERT (SELECT texto FROM ml.atividades WHERE relacao_id = rel) LIKE 'Cotou R$ 1500,00, frete incluso, na missão %', 'o texto da cotação';
  UPDATE ml.campos_extraidos SET preco = 1400 WHERE contato_id = k;
  ASSERT (SELECT count(*) FROM ml.atividades WHERE relacao_id = rel AND tipo = 'cotou') = 2, 'a cotação nova não entrou';

  -- O caso da madeireira: a missão acaba e, depois dos 6 meses de missão, ela escreve à secretária: o contato novo é a
  -- mesma pessoa.
  PERFORM ml.encerrar_missao(m, 'encerrar', false, '{}');
  r := ml.comando_criar_missao('{"papel": "secretaria", "em_nome_de": "o Jean"}', '[]', NULL);
  s := (r->>'missao_id')::bigint;
  INSERT INTO ml.contatos (missao_id, tipo, nome, numero, numero_hmac, origem, origem_detalhe, base_legal)
  VALUES (s, 'empresa', 'Madeireira', ml.normalizar_numero('11 3456-' || '0911'), h, 'convite_pesquisa', 'escreveu à secretária', 'teste')
  RETURNING id INTO ks;
  ASSERT (SELECT pessoa_id FROM ml.contatos WHERE id = ks) = p, 'a secretária criou uma pessoa nova para o mesmo número';
  ASSERT (SELECT count(*) FROM ml.pessoas WHERE numero_hmac = h) = 1, 'a pessoa repetida';
  -- O fornecedor não fica de fora de um orçamento novo (DEC-191).
  ASSERT NOT ml.no_crm_recente(h, ''), 'o fornecedor ficou de fora';

  -- A prospecção do negócio exemplo: o tipo nasce sozinho; a etapa nasce no interessado e só anda para a frente.
  b := jsonb_build_object('papel','prospeccao','negocio','Exemplo','objetivo','Prospecção de arquitetos','publico','arquitetos',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "arquitetos"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 5, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Estúdio 2','numero','11 3456-' || '0912','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Estúdio 3','numero','11 3456-' || '0913','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  ASSERT EXISTS (SELECT 1 FROM ml.tipos_crm WHERE chave = 'venda_exemplo' AND negocio = 'exemplo' AND funil), 'o tipo do negócio novo não nasceu';
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3);
  p := (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  UPDATE ml.contatos SET estado = 'respondeu' WHERE id = k;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE pessoa_id = p), 'a relação nasceu antes do interessado';
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k2;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k2), 'o não sem interesse antes criou relação';
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  rel := (SELECT id FROM ml.relacoes WHERE pessoa_id = p AND tipo = 'venda_exemplo');
  ASSERT (SELECT etapa FROM ml.relacoes WHERE id = rel) = 'interessado', 'não nasceu no interessado';
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k;
  ASSERT (SELECT etapa FROM ml.relacoes WHERE id = rel) = 'lead', 'não subiu para lead';
  -- O lead não é rebaixado pela conversa (DEC-104).
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k;
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k;
  ASSERT (SELECT etapa FROM ml.relacoes WHERE id = rel) = 'lead', 'o lead foi rebaixado';
  ASSERT (SELECT count(*) FROM ml.atividades WHERE relacao_id = rel AND tipo = 'etapa') = 2, 'a linha do tempo das etapas';
  -- O que o Jean decidiu não muda pela conversa.
  UPDATE ml.relacoes SET etapa = 'perdido', motivo_perda = 'preco', etapa_por = 'jean' WHERE id = rel;
  UPDATE ml.contatos SET estado = 'lead' WHERE id = k;
  ASSERT (SELECT etapa = 'perdido' AND motivo_perda = 'preco' FROM ml.relacoes WHERE id = rel), 'a conversa mudou o que o Jean decidiu';
  UPDATE ml.relacoes SET etapa = 'ganho', motivo_perda = NULL WHERE id = rel;
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k;
  ASSERT (SELECT etapa FROM ml.relacoes WHERE id = rel) = 'ganho', 'a conversa mexeu no ganho';
  -- O interessado que diz não fica perdido, com o motivo.
  UPDATE ml.contatos SET estado = 'interessado' WHERE id = k2;
  UPDATE ml.contatos SET estado = 'sem_interesse' WHERE id = k2;
  ASSERT (SELECT etapa = 'perdido' AND motivo_perda = 'sem_interesse' FROM ml.relacoes r2 JOIN ml.contatos c ON c.pessoa_id = r2.pessoa_id WHERE c.id = k2),
    'o interessado que disse não ficou sem a perda';

  -- A prospecção nova do mesmo negócio: desde a DEC-342 (sql/130), a trava dos 6 meses saiu; quem recebeu a abertura
  -- e a mesma empresa da busca entram de novo.
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() WHERE contato_id = k2 AND direcao = 'saida';
  UPDATE ml.contatos SET ativo = false WHERE missao_id = m;
  ASSERT NOT ml.no_crm_recente(h3, 'exemplo'), 'a trava dos 6 meses ainda deixou de fora quem recebeu a abertura';
  ASSERT NOT ml.no_crm_recente(h3, 'outro'), 'ficou de fora de outro negócio';
  itens := jsonb_build_array(
    jsonb_build_object('nome', 'Estúdio 3', 'telefone', '113456' || '0913', 'tem_whatsapp', true, 'place_id', 'lugar3', 'site', 'https://estudio3.com.br'),
    jsonb_build_object('nome', 'Estúdio 4', 'telefone', '113456' || '0914', 'tem_whatsapp', true, 'place_id', 'lugar4', 'site', 'https://www.estudio-quatro.com.br/'),
    jsonb_build_object('nome', 'Estúdio 4 filial', 'telefone', '113456' || '0915', 'tem_whatsapp', true, 'place_id', 'lugar5', 'site', 'https://estudio-quatro.com.br/filial'),
    jsonb_build_object('nome', 'Estúdio 6', 'telefone', '113456' || '0916', 'tem_whatsapp', true, 'place_id', 'lugar6', 'site', 'https://instagram.com/estudio6'));
  b_id := (ml.guardar_busca('arquitetos', 'Cidade Exemplo', itens)->>'busca_id')::bigint;
  IF b_id IS NULL THEN SELECT max(id) INTO b_id FROM ml.buscas; END IF;
  r := ml.comando_criar_missao(b || jsonb_build_object('pular_recusados', true, 'busca_id', b_id, 'busca_ate', 4),
         jsonb_build_array(
           jsonb_build_object('tipo','empresa','nome','Estúdio 3','numero','11 3456-' || '0913','numero_hmac',h3,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
           jsonb_build_object('tipo','empresa','nome','Estúdio 4','numero','11 3456-' || '0914','numero_hmac',h4,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
           jsonb_build_object('tipo','empresa','nome','Estúdio 4 filial','numero','11 3456-' || '0915','numero_hmac',h5,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
           jsonb_build_object('tipo','empresa','nome','Estúdio 6','numero','11 3456-' || '0916','numero_hmac',h6,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
         'Oi, abertura de teste.');
  ASSERT (r->>'ok')::boolean, 'a prospecção nova não abriu: ' || r::text;
  -- Ficam de fora a filial da mesma empresa no mesmo lote (DEC-188) e, vindo de uma lista, quem já recebeu a abertura
  -- a frio (DEC-391); quem só conversou não (DEC-342).
  ASSERT r->'pulados' @> '[{"posicao": 2, "motivo": "mesma_empresa"}, {"posicao": 0, "motivo": "ja_recebeu_a_frio"}]'
     AND jsonb_array_length(r->'pulados') = 2, 'os de fora: ' || r::text;
  ASSERT (SELECT count(*) FROM ml.contatos WHERE missao_id = (r->>'missao_id')::bigint) = 2, 'não entraram os 2';
  ASSERT (SELECT e2.site_dominio FROM ml.pessoas pp JOIN ml.empresas e2 ON e2.id = pp.empresa_id WHERE pp.numero_hmac = h4) = 'estudio-quatro.com.br',
    'a empresa não foi ligada pela busca';
  ASSERT (SELECT empresa_id FROM ml.empresas e2 RIGHT JOIN ml.pessoas pp ON pp.empresa_id = e2.id WHERE pp.numero_hmac = h6) IS NOT NULL, 'a empresa pelo lugar não foi ligada';
  ASSERT (SELECT site_dominio FROM ml.empresas e2 JOIN ml.pessoas pp ON pp.empresa_id = e2.id WHERE pp.numero_hmac = h6) IS NULL, 'o instagram virou site da empresa';

  -- O "pare": a pessoa, as relações e a linha do tempo saem na hora; o bloqueio fica, e não volta pessoa.
  e := (SELECT pessoa_id FROM ml.contatos WHERE id = k2);
  INSERT INTO ml.bloqueios (numero_hmac) VALUES (h3);
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = e) AND NOT EXISTS (SELECT 1 FROM ml.relacoes WHERE pessoa_id = e)
     AND NOT EXISTS (SELECT 1 FROM ml.atividades WHERE pessoa_id = e), 'o pare deixou o CRM';
  ASSERT (SELECT pessoa_id FROM ml.contatos WHERE id = k2) IS NULL, 'o contato ficou com a pessoa apagada';
  INSERT INTO ml.mensagens (contato_id, numero_hmac, direcao, texto, tipo, estado) VALUES (k2, h3, 'entrada', 'pare', 'texto', 'recebida');
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = h3), 'a pessoa do bloqueado voltou';

  -- O "esquecer": o CRM da pessoa sai junto.
  e := (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  r := ml.esquecer_contato(k, false, false, NULL);
  ASSERT (r->>'ok')::boolean, 'o esquecer falhou: ' || r::text;
  ASSERT NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = e), 'o esquecer deixou a pessoa';

  -- A limpeza: a relação e a pessoa sem conversa há 6 meses saem; a empresa sem pessoa também.
  p := (SELECT id FROM ml.pessoas WHERE numero_hmac = h);
  UPDATE ml.pessoas SET ultima_conversa_em = now() - interval '6 months 1 day', criada_em = now() - interval '7 months' WHERE id = p;
  UPDATE ml.relacoes SET ultima_conversa_em = now() - interval '6 months 1 day' WHERE pessoa_id = p;
  UPDATE ml.empresas SET criada_em = now() - interval '2 days';
  r := ml.limpeza_diaria();
  ASSERT (r->'apagados'->>'crm_relacoes')::int >= 1 AND NOT EXISTS (SELECT 1 FROM ml.pessoas WHERE id = p), 'a limpeza deixou o CRM velho: ' || r::text;
  ASSERT EXISTS (SELECT 1 FROM ml.pessoas WHERE numero_hmac = h4), 'a limpeza apagou quem conversou agora';
END
$t$;
ROLLBACK;
