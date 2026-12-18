-- Teste: para fora, só "Maria" (DEC-484, trava 144). O roteiro que entra com "Maria Luísa" fica só com "Maria", sem
-- mudar o resto do texto; a ml.abertura_vale recusa o nome interno; o nome de outra pessoa fica. Dados inventados.
BEGIN;
DO $t$
DECLARE
  b jsonb; r jsonb; m bigint; rid bigint; ro ml.roteiros;
  h1 text := encode(sha256('i240a'::bytea), 'hex');
BEGIN
  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40))
    ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_rxsync', 'Manual de teste.', repeat('a', 40));
  b := jsonb_build_object('papel','prospeccao','negocio','rxsync','objetivo','Prospecção de teste 240','publico','clínicas',
         'em_nome_de','o RXSync','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro', '{"nicho": "clínicas 240"}'::jsonb, 'ritmo_prospeccao', '{"por_dia": 50, "intervalo_min": 1}'::jsonb);
  r := ml.comando_criar_missao(b, jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Exemplo','numero','47 3456-' || '0240','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Oi, abertura de teste?');
  m := (r->>'missao_id')::bigint;
  rid := ml.guardar_roteiro(m, jsonb_build_object('nicho', 'clínicas 240',
           'abertura_b', E'Oi, boa tarde. Maria Luísa aqui, do RXSync\nVocês atendem o WhatsApp à noite?'),
           E'Boa tarde! Sou a Maria Luisa, trabalho com o RXSync\nQuem responde o WhatsApp depois das seis?');
  SELECT * INTO ro FROM ml.roteiros WHERE id = rid;
  ASSERT ro.abertura_a = E'Boa tarde! Sou a Maria, trabalho com o RXSync\nQuem responde o WhatsApp depois das seis?', 'a abertura A: ' || ro.abertura_a;
  ASSERT ro.abertura_b = E'Oi, boa tarde. Maria aqui, do RXSync\nVocês atendem o WhatsApp à noite?', 'a abertura B: ' || ro.abertura_b;
  -- Mudar o roteiro por UPDATE também passa pelo gatilho.
  UPDATE ml.roteiros SET abertura_b = E'Maria  Luiza aqui\nTudo bem?' WHERE id = rid;
  ASSERT (SELECT abertura_b FROM ml.roteiros WHERE id = rid) = E'Maria aqui\nTudo bem?', 'o UPDATE do roteiro';
  -- A conferência da abertura.
  ASSERT ml.abertura_vale(E'Oi, Maria Luísa aqui, da RXSync\nTudo bem?') = 'abertura_nome', 'a abertura com o nome interno passou';
  ASSERT ml.abertura_vale(E'Oi, Maria aqui, da RXSync\nTudo bem?') IS NULL, 'a abertura com "Maria" foi recusada';
  ASSERT ml.abertura_vale(E'Oi, sou a Mariana, da RXSync\nTudo bem?') IS NULL, 'outro nome foi recusado';
  -- Só o nome: o resto do texto, igual.
  ASSERT ml.so_maria('A Maria Luísa da Silva e a Mariana Luísa') = 'A Maria da Silva e a Mariana Luísa', 'a troca: ' || ml.so_maria('A Maria Luísa da Silva e a Mariana Luísa');
  ASSERT ml.so_maria(NULL) IS NULL, 'o nulo';
END
$t$;
ROLLBACK;
