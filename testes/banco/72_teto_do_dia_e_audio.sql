-- Teste: o teto do dia (R$ 15 na DEC-238; R$ 40 desde a DEC-343) e a transcrição do áudio no teto (sql/068; DEC-238, DEC-239, trava 62). O teto do dia
-- vale desde já; cada áudio transcrito entra no diário com os segundos e o custo pelo preço por minuto, sem custo quando
-- a transcrição falha; e esse custo conta no teto. Dados inventados.
BEGIN;
DO $t$
DECLARE
  r jsonb; m bigint; k bigint; d ml.diario; c jsonb; v_cambio numeric;
  h1 text := encode(sha256('c71a'::bytea), 'hex');
BEGIN
  ASSERT (SELECT teto_dia_reais FROM ml.verba WHERE id) = 40, 'o teto do dia não é R$ 40 (DEC-343)';
  ASSERT (SELECT (precos -> 'gpt-transcribe' ->> 'minuto')::numeric FROM ml.ia_config WHERE id) = 0.0045, 'o preço do áudio';
  v_cambio := (SELECT cambio FROM ml.verba WHERE id);

  PERFORM ml.marcar_numero(true);
  INSERT INTO ml.manuais (papel, texto, commit_origem) VALUES ('prospeccao', 'manual da prospecção', repeat('a', 40)),
    ('vendas', 'manual de vendas', repeat('a', 40)) ON CONFLICT (papel) DO NOTHING;
  PERFORM ml.publicar_manual('negocio_exemplo', 'Manual de teste.', repeat('a', 40));
  r := ml.comando_criar_missao(jsonb_build_object('papel','prospeccao','negocio','exemplo','objetivo','Prospecção de teste',
         'publico','clínicas','em_nome_de','a Empresa Exemplo','aprovar_antes',false,'janela','{"dias":[1,2,3,4,5,6,7]}'::jsonb,
         'roteiro','{"nicho": "clínicas"}'::jsonb), jsonb_build_array(
         jsonb_build_object('tipo','empresa','nome','Clínica Serra Um','numero','11 3456-' || '0971','numero_hmac',h1,'origem','pesquisa','origem_detalhe','teste','base_legal','teste')),
       'Boa tarde! Quem responde o WhatsApp da clínica à noite?');
  ASSERT (r->>'ok')::boolean, 'a prospecção não abriu: ' || r::text;
  m := (r->>'missao_id')::bigint;
  k := (SELECT id FROM ml.contatos WHERE missao_id = m AND numero_hmac = h1);

  -- Dois minutos de áudio: US$ 0,009, em reais pelo câmbio; a linha leva os segundos, a missão e o apelido.
  r := ml.registrar_transcricao(120, k);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'transcrever' ORDER BY id DESC LIMIT 1;
  ASSERT d.audio_segundos = 120 AND d.custo_usd = 0.009 AND d.custo_reais = 0.009 * v_cambio AND d.empresa = 'openai'
    AND d.modelo = 'gpt-transcribe' AND d.missao_id = m AND d.apelido ~ '^c-[0-9a-f]{8}$' AND d.resultado = 'ok',
    'a linha da transcrição: ' || row_to_json(d)::text;
  ASSERT (r->>'segundos')::integer = 120, 'o retorno: ' || r::text;

  -- A que falhou entra sem custo; os segundos fora da faixa ficam dentro dela.
  PERFORM ml.registrar_transcricao(90, k, 'falhou');
  SELECT * INTO d FROM ml.diario WHERE operacao = 'transcrever' ORDER BY id DESC LIMIT 1;
  ASSERT d.resultado = 'falhou' AND d.custo_reais = 0 AND d.audio_segundos = 90, 'a que falhou: ' || row_to_json(d)::text;
  PERFORM ml.registrar_transcricao(-5, NULL);
  SELECT * INTO d FROM ml.diario WHERE operacao = 'transcrever' ORDER BY id DESC LIMIT 1;
  ASSERT d.audio_segundos = 0 AND d.custo_reais = 0 AND d.apelido IS NULL, 'os segundos negativos: ' || row_to_json(d)::text;

  -- O áudio conta no teto: com o teto do dia logo acima do que já se gastou, uma hora de áudio corta o dia.
  c := ml.verba_conta();
  ASSERT c->>'corta' IS NULL, 'cortou antes: ' || c::text;
  UPDATE ml.verba SET teto_dia_reais = (c->>'gasto_dia')::numeric + 0.5;
  PERFORM ml.registrar_transcricao(3600, k);
  c := ml.verba_conta();
  ASSERT c->>'corta' = 'dia', 'o áudio não contou no teto do dia: ' || c::text;

  -- A transcrição não vira modelo nem reserva de um papel (o provedor é openai_audio).
  BEGIN
    UPDATE ml.modelos SET reserva = 'gpt-transcribe' WHERE papel = 'maria';
    RAISE EXCEPTION 'aceitou a transcrição como reserva';
  EXCEPTION WHEN raise_exception THEN
    IF SQLERRM = 'aceitou a transcrição como reserva' THEN RAISE; END IF;
  END;
END
$t$;
ROLLBACK;
