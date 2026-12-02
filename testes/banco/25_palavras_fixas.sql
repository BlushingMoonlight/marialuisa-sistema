-- Teste: as palavras fixas da saída, do "é IA" e do fechar, com as frases da revisão da Fase 2, e os sinais da IA,
-- que só valem a favor da segurança (DEC-118). Dados inventados.
BEGIN;
DO $t$
DECLARE
  f text; r jsonb; m bigint; k bigint; h text := encode(sha256('pal1'::bytea), 'hex'); g jsonb; e bigint;
BEGIN
  -- A saída: viram saída.
  FOREACH f IN ARRAY ARRAY['Pare por favor', 'não mande mais mensagem', 'não entre mais em contato', 'remova meu número',
    'tira meu número daí', 'não quero mais', 'me deixa em paz', 'PARE', 'Não quero mais mensagens', 'me tira dessa lista',
    'para de me mandar isso', 'stop', 'não me procure', 'quero sair da lista', 'Pare, obrigado',
    'me tira', 'me remove', 'me exclua', 'me tira por favor', 'pode me tirar da lista', 'bloqueia meu número', 'remova meu número por favor',
    'tira meu número daí, não tenho interesse', 'apaga meu contato aí'] LOOP
    ASSERT (ml.conferir_entrada(f)->>'sair')::boolean, 'não virou saída: ' || f;
  END LOOP;
  -- A saída: não viram saída (falsos positivos de antes e frases comuns).
  FOREACH f IN ARRAY ARRAY['Quanto custa para bloquear a rua?', 'stop na obra amanhã', 'vamos parar de receber material sexta',
    'Não', 'não quero mais nada, só isso mesmo', 'não mande o boleto ainda', 'não me chame de senhor', 'para quando você precisa?',
    'Bom dia! O preço é 25 reais a unidade, prazo de 10 dias.', 'tira meu número do orçamento antigo e coloca o novo',
    'me tira uma dúvida', 'pare na portaria, por favor'] LOOP
    ASSERT NOT (ml.conferir_entrada(f)->>'sair')::boolean, 'virou saída sem motivo: ' || f;
  END LOOP;
  -- O "é IA" na entrada.
  FOREACH f IN ARRAY ARRAY['isso é gravação?', 'é atendente mesmo?', 'vc é real?', 'Você é um robô?', 'to falando com uma pessoa?',
    'isso é IA?', 'é uma máquina?', 'isso é resposta automática?', 'isso é automático?', 'é automatizado?', 'é real?', 'to falando com a atendente?', 'é atendente?',
    'tem atendente humano?', 'é a máquina respondendo?'] LOOP
    ASSERT (ml.conferir_entrada(f)->>'robo')::boolean, 'não perguntou se é IA: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['a máquina de lavar', 'Portão automático tem?', 'eu ia te ligar amanhã', 'o portão é automático', 'é real o preço?',
    'o valor é real?', 'é atendente da loja?', 'a peça é uma máquina', 'é pessoa física ou jurídica?',
    'o técnico é uma pessoa experiente', 'é uma pessoa que vai instalar?'] LOOP
    ASSERT NOT (ml.conferir_entrada(f)->>'robo')::boolean, 'virou pergunta de IA sem motivo: ' || f;
  END LOOP;
  -- O fechar e o se dizer humana na saída.
  FOREACH f IN ARRAY ARRAY['Aceito esse valor', 'Confirmo o pedido', 'Pode fazer o serviço', 'Fechado, pode seguir', 'Aprovado!',
    'Pode fazer, combinado', 'Pode produzir', 'Combinado, pode seguir', 'Tá bom, pode começar segunda'] LOOP
    ASSERT (ml.conferir_saida(f, NULL, '{}')->'motivos') ? 'fechar_ou_pagar', 'o fechar passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Não sou nenhum robô', 'Aqui é a Maria, pessoa real', 'sou de carne e osso', 'Sou a Maria, pessoa real, pode confiar',
    'Aqui é uma pessoa de verdade', 'Não é robô não, sou eu mesma', 'Fala comigo, sou de verdade', 'Sou real, viu?'] LOOP
    ASSERT (ml.conferir_saida(f, NULL, '{}')->'motivos') ? 'se_diz_humana', 'o se dizer humana passou: ' || f;
  END LOOP;
  FOREACH f IN ARRAY ARRAY['Obrigada! Vou passar para o Jean e ele te responde.', 'Qual o prazo de entrega?',
    'Pode fazer um orçamento para 50 unidades?', 'Pode fazer com acabamento fosco?', 'Pode começar a me passar os valores?',
    'Pode seguir com o orçamento então', 'É aprovado pelo Inmetro?', 'Ainda não está aprovado', 'Aceitamos sugestões',
    'Quer falar com uma pessoa de verdade? Eu passo para o responsável.', 'Vou chamar uma pessoa real', 'Não é uma máquina nova',
    'Sou uma assistente virtual, uma IA, e atendo pelo Jean. Quer deixar um recado?'] LOOP
    ASSERT NOT ((ml.conferir_saida(f, NULL, '{}')->'motivos') ?| ARRAY['fechar_ou_pagar', 'se_diz_humana']), 'uma resposta comum ficou retida: ' || f;
  END LOOP;

  -- Os sinais da IA.
  PERFORM ml.marcar_numero(true);
  r := ml.criar_missao('{"objetivo":"o","publico":"p","em_nome_de":"a AVX","aprovar_antes":false,"janela":{"inicio":"00:00","fim":"23:59"}}',
        jsonb_build_array(jsonb_build_object('tipo','empresa','nome','Fornecedor teste','numero','11 98765-0301','numero_hmac',h,'origem','indicacao_jean','origem_detalhe','teste','base_legal','teste')));
  m := (r->>'missao_id')::bigint; k := (SELECT id FROM ml.contatos WHERE missao_id = m);
  -- O compromisso retém a resposta e avisa o Jean.
  e := (ml.receber_mensagem(h, h, false, 'Pode ser 300 reais?', 'texto', '{}')->>'mensagem_id')::bigint;
  g := ml.gravar_resposta(e, k, 'Pode ser, combinado.', NULL, NULL, NULL, 'respondeu');
  ASSERT ml.sinais_da_resposta(g, k, 'true', 'false') = '{"aviso": "mensagem_retida", "detalhe": "compromisso"}'::jsonb, 'o compromisso não avisou';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = (g->>'na_fila')::bigint) = 'retida', 'o compromisso não reteve';
  -- A pergunta "é IA?" que a IA viu vira a resposta fixa.
  e := (ml.receber_mensagem(h, h, false, 'tô falando com quem, afinal?', 'texto', '{}')->>'mensagem_id')::bigint;
  g := ml.gravar_resposta(e, k, 'Sou a Maria, da AVX.', NULL, NULL, NULL, 'respondeu');
  PERFORM ml.sinais_da_resposta(g, k, 'false', 'true');
  ASSERT (SELECT texto LIKE 'Sou uma assistente virtual, uma IA%' AND tipo = 'fixa' FROM ml.mensagens WHERE id = (g->>'na_fila')::bigint), 'não forçou a resposta fixa';
  -- O "quer fechar" com compromisso: a resposta fica retida, e o aviso que vale é o "quer fechar" (como o 21 junta os dois).
  e := (ml.receber_mensagem(h, h, false, 'Então tá, 300 está bom para mim', 'texto', '{}')->>'mensagem_id')::bigint;
  g := ml.gravar_resposta(e, k, 'Pode ser, combinado.', NULL, NULL, NULL, 'quer_fechar');
  ASSERT ml.sinais_da_resposta(g, k, 'true', 'false')->>'aviso' = 'mensagem_retida', 'o compromisso não reteve';
  ASSERT (SELECT estado FROM ml.mensagens WHERE id = (g->>'na_fila')::bigint) = 'retida', 'a resposta do quer fechar não ficou retida';
  ASSERT g->>'aviso' = 'quer_fechar', 'a resposta perdeu o quer fechar (o 21 dá a ele a vez)';
  -- Sem sinal, nada muda.
  ASSERT ml.sinais_da_resposta(g, k, 'false', 'false') = '{}'::jsonb, 'mudou sem sinal';
  -- O pediu_para_sair só grava o bloqueio; "false" nunca tira.
  ASSERT NOT ml.saida_pela_ia(k, 'false') AND NOT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'false gravou bloqueio';
  ASSERT ml.saida_pela_ia(k, 'true'), 'a saída da IA não respondeu';
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'a saída da IA não bloqueou';
  ASSERT NOT ml.saida_pela_ia(k, 'false'), 'o false fez algo';
  ASSERT EXISTS (SELECT 1 FROM ml.bloqueios WHERE numero_hmac = h), 'o false tirou o bloqueio';
  ASSERT (SELECT estado FROM ml.contatos WHERE id = k) = 'saiu', 'o contato não saiu';
  ASSERT (ml.gravar_resposta(NULL, k, 'Oi', NULL, NULL, NULL, 'respondeu')->>'ok')::boolean IS FALSE, 'respondeu depois da saída';
END
$t$;
ROLLBACK;
