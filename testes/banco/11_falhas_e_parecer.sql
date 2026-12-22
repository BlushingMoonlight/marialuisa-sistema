-- Teste: a falha aberta avisa uma vez só (DEC-038, DEC-039) e o parecer com citações de até 200 letras (trava 10). Dados inventados.
BEGIN;
DO $t$
DECLARE r jsonb; m bigint; k bigint;
BEGIN
  r := ml.registrar_falha('20 - Conversas - Receber mensagem', 'Ler', 'NodeApiError:500');
  ASSERT (r->>'nova')::boolean, 'a primeira falha não veio como nova';
  r := ml.registrar_falha('20 - Conversas - Receber mensagem', 'Ler', 'NodeApiError:500');
  ASSERT NOT (r->>'nova')::boolean, 'a mesma falha avisou de novo';
  ASSERT (SELECT vezes FROM ml.falhas) = 2, 'não somou';
  -- Outro nó que também pode deixar alguém para trás é outra falha (DEC-540).
  ASSERT (ml.registrar_falha('20 - Conversas - Receber mensagem', 'Outro nó', 'NodeApiError:500')->>'nova')::boolean, 'o outro nó ficou calado';
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"dias":[1,2,3,4,5,6,7]}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','E','numero','11 3456-0201','numero_hmac',encode(sha256(convert_to('par1','UTF8')),'hex'),'origem','pesquisa','origem_detalhe','s','base_legal','b')));
  m := (r->>'missao_id')::bigint; SELECT id INTO k FROM ml.contatos WHERE missao_id = m;
  BEGIN PERFORM ml.gravar_parecer(m, 'p', jsonb_build_array(jsonb_build_object('contato_id', k, 'texto', repeat('a', 201))));
    ASSERT false, 'citação de 201 letras passou';
  EXCEPTION WHEN raise_exception THEN NULL; END;
  r := ml.gravar_parecer(m, 'p', jsonb_build_array(jsonb_build_object('contato_id', k, 'texto', repeat('a', 200))));
  ASSERT (r->>'ok')::boolean AND (SELECT estado FROM ml.missoes WHERE id = m) = 'parecer_pronto', 'parecer certo não entrou';
END
$t$;
ROLLBACK;
