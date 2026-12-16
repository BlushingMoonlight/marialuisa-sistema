-- Teste: o nome que é rótulo nunca vira nome do contato (DEC-449, trava 134). Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; h1 text := encode(sha256('rotulo1'::bytea), 'hex'); h2 text := encode(sha256('rotulo2'::bytea), 'hex');
  h3 text := encode(sha256('rotulo3'::bytea), 'hex');
BEGIN
  -- A função: o texto fixo do banco, o "Quem" sozinho e os rótulos são rótulo; um nome de verdade, não.
  ASSERT ml.nome_e_rotulo('Quem deixou o telefone no site da RXSync'), 'o texto fixo do banco não é rótulo';
  ASSERT ml.nome_e_rotulo('Quem'), 'o "Quem" não é rótulo';
  ASSERT ml.nome_e_rotulo(' nome: '), 'o "Nome" não é rótulo';
  ASSERT ml.nome_e_rotulo('Não informado'), 'o "Não informado" não é rótulo';
  ASSERT ml.nome_e_rotulo(''), 'o vazio não é rótulo';
  ASSERT NOT ml.nome_e_rotulo('Ana Inventada'), 'um nome de verdade virou rótulo';
  ASSERT NOT ml.nome_e_rotulo('Quênia Inventada'), 'um nome que começa como "Que" virou rótulo';
  -- Nomes em outro alfabeto não são rótulo (o ml.nome_para_juntar os zera); só o que não tem letra nenhuma é.
  ASSERT NOT ml.nome_e_rotulo('Иван'), 'um nome em cirílico virou rótulo';
  ASSERT NOT ml.nome_e_rotulo('李明'), 'um nome em chinês virou rótulo';
  ASSERT NOT ml.nome_e_rotulo('محمد'), 'um nome em árabe virou rótulo';
  ASSERT ml.nome_e_rotulo(' - 123 .'), 'o texto sem letra nenhuma não é rótulo';
  -- O gatilho: no INSERT, o rótulo vira vazio, e o nome de verdade fica.
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(
          jsonb_build_object('tipo','pessoa','nome','Quem deixou o telefone no site da RXSync','numero','11 98765-0911','numero_hmac',h1,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste'),
          jsonb_build_object('tipo','pessoa','nome','Quem','numero','11 98765-0912','numero_hmac',h2,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste'),
          jsonb_build_object('tipo','pessoa','nome','Ana Inventada','numero','11 98765-0913','numero_hmac',h3,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint;
  ASSERT (SELECT nome FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1) = '', 'o texto fixo ficou no nome';
  ASSERT (SELECT nome FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2) = '', 'o "Quem" ficou no nome';
  ASSERT (SELECT nome FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3) = 'Ana Inventada', 'o nome de verdade saiu';
  UPDATE ml.contatos SET nome = 'Иван' WHERE missao_id = m AND numero_hmac = h1;
  ASSERT (SELECT nome FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1) = 'Иван', 'o nome em cirílico saiu no UPDATE';
  -- No UPDATE também; e o nome vazio é aceito.
  UPDATE ml.contatos SET nome = 'Não informado' WHERE missao_id = m AND numero_hmac = h3;
  ASSERT (SELECT nome FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3) = '', 'o rótulo no UPDATE ficou no nome';
  UPDATE ml.contatos SET nome = 'Ana Inventada' WHERE missao_id = m AND numero_hmac = h3;
  ASSERT (SELECT nome FROM ml.contatos WHERE missao_id = m AND numero_hmac = h3) = 'Ana Inventada', 'o nome de verdade no UPDATE saiu';
  -- O contexto do aviso do contato sem nome não traz nome (o 30 diz "uma pessoa").
  ASSERT ml.contexto_do_aviso('contato_respondeu', '', jsonb_build_object('contato',
           (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h2))::text) ->> 'nome' IS NULL, 'o contexto trouxe um nome';
END
$t$;
ROLLBACK;
