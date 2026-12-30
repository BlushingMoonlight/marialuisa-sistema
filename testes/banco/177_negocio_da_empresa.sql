-- Teste: o negócio que ligou a empresa à pessoa do CRM (sql/177; DEC-393, trava 111). Um caso por caminho: a pesquisa
-- da prospecção, a indicação de quem decide, o "mesma empresa" do comando 60 e a junção das fichas gravam o negócio;
-- o negócio que não é da AVX nem da RXSync fica vazio; o aviso mostra a empresa só no aviso daquele negócio, e no vazio
-- segue a DEC-378. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; b jsonb; m bigint; k bigint; k2 bigint; b_id bigint; pa bigint; pb bigint; e bigint; x record;
  h1 text := encode(sha256('n177a'::bytea), 'hex'); h2 text := encode(sha256('n177b'::bytea), 'hex');
  hi text := encode(sha256('n177i'::bytea), 'hex'); num text := '5547' || '99876' || '0177';
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste','publico','clínicas',
         'em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo 177','numero','47 3456-' || '0177','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste'),
         jsonb_build_object('tipo','empresa','nome','Clínica Modelo 177','numero','47 3456-' || '0178','numero_hmac',h2,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste.');
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);
  k2 := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2);
  pa := (SELECT pessoa_id FROM ml.contatos WHERE id = k);
  pb := (SELECT pessoa_id FROM ml.contatos WHERE id = k2);
  ASSERT pa IS NOT NULL AND pb IS NOT NULL, 'as fichas do CRM';
  ASSERT (SELECT count(*) FROM ml.pessoas WHERE empresa_negocio IS NOT NULL) = 0, 'o que já existia não ficou vazio';

  -- 1. A pesquisa da prospecção: o negócio da missão; o negócio que não é marca fica vazio.
  b_id := (ml.guardar_busca('clínicas', 'Cidade Exemplo', jsonb_build_array(
    jsonb_build_object('nome', 'Clínica Exemplo 177', 'telefone', '473456' || '0177', 'tem_whatsapp', true, 'place_id', 'lugar177', 'site', 'https://clinica177.com.br'),
    jsonb_build_object('nome', 'Clínica Modelo 177', 'telefone', '473456' || '0178', 'tem_whatsapp', true, 'place_id', 'lugar178', 'site', 'https://modelo178.com.br')))->>'busca_id')::bigint;
  IF b_id IS NULL THEN SELECT max(id) INTO b_id FROM ml.buscas; END IF;
  UPDATE ml.pessoas SET empresa_id = NULL, empresa_negocio = NULL WHERE id IN (pa, pb);
  ASSERT ml.ligar_empresas_da_busca(jsonb_build_object('busca_id', b_id), m) = 2, 'a busca não ligou as duas';
  ASSERT (SELECT bool_and(empresa_id IS NOT NULL AND empresa_negocio IS NULL) FROM ml.pessoas WHERE id IN (pa, pb)), 'o negócio "exemplo" virou marca';
  UPDATE ml.pessoas SET empresa_id = NULL WHERE id IN (pa, pb);
  UPDATE ml.missoes SET negocio = 'rxsync' WHERE id = m;
  ASSERT ml.ligar_empresas_da_busca(jsonb_build_object('busca_id', b_id), m) = 2, 'a busca da RXSync';
  ASSERT (SELECT bool_and(empresa_id IS NOT NULL AND empresa_negocio = 'rxsync') FROM ml.pessoas WHERE id IN (pa, pb)), 'a busca não gravou o negócio';

  -- 2. A indicação de quem decide: a indicada leva a empresa e o negócio de quem indicou; empresa nova, o da missão.
  UPDATE ml.pessoas SET empresa_id = NULL, empresa_negocio = NULL WHERE id = pa;
  UPDATE ml.missoes SET negocio = 'avx' WHERE id = m;
  UPDATE ml.mensagens SET estado = 'enviada', enviada_em = now() - interval '1 hour' WHERE contato_id IN (k, k2) AND direcao = 'saida';
  PERFORM ml.receber_mensagem(h1, h1, false, 'Propostas são com a Fulana, 47 99876-' || '0177', 'texto', '{}');
  r := ml.registrar_indicacao(k, 'Fulana', '47 99876-' || '0177', num, hi, 'comercial', 'Oi, Fulana, tudo bem?');
  SELECT p.empresa_id, p.empresa_negocio INTO x FROM ml.pessoas p JOIN ml.contatos c ON c.pessoa_id = p.id WHERE c.numero_hmac = hi;
  ASSERT x.empresa_id IS NOT NULL AND x.empresa_negocio = 'avx', 'a indicada: ' || COALESCE(r::text, 'nulo') || ' ' || x::text;
  ASSERT (SELECT empresa_negocio = 'avx' AND empresa_id = x.empresa_id FROM ml.pessoas WHERE id = pa), 'quem indicou não ficou com o negócio';

  -- 3. O "mesma empresa" do comando 60: o negócio que o Jean disse.
  UPDATE ml.pessoas SET empresa_id = NULL, empresa_negocio = NULL WHERE id IN (pa, pb);
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'mesma_empresa', 'pessoa_id', pa, 'outra_id', pb, 'empresa', 'Rede 177', 'negocio', 'rxsync'));
  ASSERT (r->>'ok')::boolean, 'a mesma empresa: ' || r::text;
  ASSERT (SELECT bool_and(empresa_negocio = 'rxsync') AND count(DISTINCT empresa_id) = 1 FROM ml.pessoas WHERE id IN (pa, pb)), 'o comando 60 não gravou o negócio';
  -- Sem o negócio no pedido, fica o que a empresa já tinha.
  UPDATE ml.pessoas SET empresa_id = NULL, empresa_negocio = NULL WHERE id = pb;
  r := ml.comando_atualizar_crm(jsonb_build_object('acao', 'mesma_empresa', 'pessoa_id', pb, 'outra_id', pa));
  ASSERT (r->>'ok')::boolean AND (SELECT empresa_negocio FROM ml.pessoas WHERE id = pb) = 'rxsync', 'o negócio que a empresa tinha: ' || r::text;

  -- 4. A junção das fichas: a empresa e o negócio andam juntos.
  UPDATE ml.pessoas SET empresa_id = NULL, empresa_negocio = NULL WHERE id = pb;
  UPDATE ml.pessoas SET empresa_negocio = 'avx' WHERE id = pa;
  e := (SELECT empresa_id FROM ml.pessoas WHERE id = pa);
  UPDATE ml.contatos SET pessoa_id = NULL WHERE id = k2;
  PERFORM ml.juntar_pessoas_crm(pa, pb);
  ASSERT (SELECT empresa_id = e AND empresa_negocio = 'avx' FROM ml.pessoas WHERE id = pb), 'a junção perdeu o negócio';
  UPDATE ml.contatos SET pessoa_id = pb WHERE id IN (k, k2);

  -- 5. O aviso: a empresa só no aviso daquele negócio, mesmo com relação nos dois; no vazio, a DEC-378.
  UPDATE ml.contatos SET marca = 'avx' WHERE id = k;
  INSERT INTO ml.relacoes (pessoa_id, tipo) SELECT pb, t.chave FROM ml.tipos_crm t WHERE t.negocio IN ('avx', 'rxsync') AND t.funil
    ON CONFLICT DO NOTHING;
  ASSERT (SELECT count(DISTINCT t.negocio) FROM ml.relacoes rr JOIN ml.tipos_crm t ON t.chave = rr.tipo WHERE rr.pessoa_id = pb) = 2, 'as relações nos dois';
  r := ml.contexto_do_aviso('contato_respondeu', '', jsonb_build_object('contato', k)::text);
  ASSERT r->>'empresa' IS NOT NULL, 'a empresa da AVX não entrou no aviso da AVX: ' || r::text;
  UPDATE ml.contatos SET marca = 'rxsync' WHERE id = k;
  r := ml.contexto_do_aviso('contato_respondeu', '', jsonb_build_object('contato', k)::text);
  ASSERT NOT r ? 'empresa', 'a empresa da AVX entrou no aviso da RXSync: ' || r::text;
  -- No vazio, com relação nos dois negócios, fica de fora (DEC-378).
  UPDATE ml.pessoas SET empresa_negocio = NULL WHERE id = pb;
  r := ml.contexto_do_aviso('contato_respondeu', '', jsonb_build_object('contato', k)::text);
  ASSERT NOT r ? 'empresa', 'o vazio nos dois negócios mostrou a empresa: ' || r::text;
  RAISE NOTICE 'O negócio da empresa: 5 caminhos certos.';
END
$t$;
ROLLBACK;
