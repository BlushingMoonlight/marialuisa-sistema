-- 284_ajuda_no_teste.sql — O Jean de prontidão quando alguém em teste ou configurando a RXSync pede ajuda ou trava (DEC-535,
-- trava 166; pedido do Jean em 22/12/2026).
--
-- Quem usa: o 21 (o "Ler o contexto", ml.ajuda_vale; o "Ver se precisa de ajuda", ml.ajuda_na_rxsync, depois de gravar a
--   resposta) e o 30, que escreve o aviso "ajuda_no_teste", sempre na hora.
-- Pode rodar de novo: sim (CREATE TABLE IF NOT EXISTS, CREATE OR REPLACE).
-- O que é:
--   - ml.ajudas_avisadas: um aviso por pessoa por assunto (o passo) e por dia, e um segundo só se piorar. Nunca o texto dela.
--   - ml.comecou_na_rxsync: a pessoa já começou (o cadastro, o teste, a configuração)? Pelo banco ou pelo que ela disse.
--   - ml.sinal_de_ajuda e ml.passo_da_ajuda: o pedido de ajuda e o passo, pelo texto, para quando a IA não marca.
--   - ml.ajuda_na_rxsync: junta o que a IA marcou com o texto, decide se avisa e monta o detalhe.
-- O aviso não pausa a conversa, não abre escalada e não manda nada à pessoa.
-- Apaga dado: não.
-- Sem BEGIN/COMMIT: o arquivo inteiro já roda numa transação.

SET LOCAL lock_timeout = '5s';
SET LOCAL statement_timeout = '60s';

CREATE TABLE IF NOT EXISTS ml.ajudas_avisadas (
  id          bigint      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  contato_id  bigint      NOT NULL REFERENCES ml.contatos(id) ON DELETE CASCADE,
  passo       text        NOT NULL CHECK (passo IN ('cadastro', 'conta', 'formulario', 'whatsapp', 'agenda', 'teste', 'painel', 'pagamento', 'outro')),
  sinal       text        NOT NULL CHECK (sinal IN ('pediu_ajuda', 'travou', 'quer_pessoa')),
  piorou      boolean     NOT NULL DEFAULT false,
  mensagem_id bigint      NOT NULL,
  avisada_em  timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX IF NOT EXISTS ajudas_avisadas_contato ON ml.ajudas_avisadas (contato_id, avisada_em DESC);
COMMENT ON TABLE  ml.ajudas_avisadas IS 'Quem pediu ajuda ou travou no teste ou na configuração da RXSync, e o Jean já soube (DEC-535, trava 166): uma linha por aviso. Um por pessoa por assunto e por dia, e um segundo só se piorar. Nunca o texto da pessoa.';
COMMENT ON COLUMN ml.ajudas_avisadas.contato_id IS 'De quem é; o esquecido leva a linha junto.';
COMMENT ON COLUMN ml.ajudas_avisadas.passo IS 'O assunto: o passo em que a pessoa está, da lista fixa.';
COMMENT ON COLUMN ml.ajudas_avisadas.sinal IS 'O sinal avisado: pediu ajuda, travou ou quer uma pessoa.';
COMMENT ON COLUMN ml.ajudas_avisadas.piorou IS 'O segundo aviso: travou de novo depois da resposta da Maria, ou pediu uma pessoa.';
COMMENT ON COLUMN ml.ajudas_avisadas.mensagem_id IS 'A mensagem da pessoa que levou ao aviso.';
COMMENT ON COLUMN ml.ajudas_avisadas.avisada_em IS 'Quando foi; por 7 dias, o pedido de ajuda no mesmo passo não avisa de novo.';

CREATE OR REPLACE FUNCTION ml.ajuda_vale(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- A conversa da RXSync, e a secretária (quem escreve ao número dela sem missão pode ser alguém em teste).
  SELECT COALESCE((SELECT ml.marca_do_contato(k.id) = 'rxsync' OR k.negocio_interesse = 'rxsync'
                       OR (mi.papel = 'secretaria' AND k.negocio_interesse IS NULL AND k.marca IS NULL)
                   FROM ml.contatos k JOIN ml.missoes mi ON mi.id = k.missao_id
                   WHERE k.id = p_contato AND k.tipo <> 'grupo' AND k.esquecido_em IS NULL AND k.apagado_em IS NULL), false);
$fn$;
COMMENT ON FUNCTION ml.ajuda_vale(bigint) IS 'Workflow 21: esta conversa pode ser de alguém em teste ou configurando a RXSync (DEC-535)? Nunca a da AVX nem o grupo.';

CREATE OR REPLACE FUNCTION ml.disse_que_comecou(p_texto text)
RETURNS boolean
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- O cadastro na prefeitura, a conta no banco e o teste de outro sistema não contam; "fiz a conta" é de somar, não de criar.
  SELECT t ~ ('\m((criei|abri) (a |uma |minha |nossa )?conta'
              || '|(criei|fiz|terminei|preenchi|conclui|comecei) (o |um |meu |nosso )?(cadastro|formulario)'
              || '|acabei de (criar|abrir) (a |uma |minha |nossa )?conta|acabei de (fazer|criar|preencher|terminar|concluir|comecar) (o |a |um |meu |minha |nosso )?(cadastro|formulario|teste|configuracao)'
              || '|(me|nos) (cadastrei|cadastramos)|comecei (o |a |meu |minha |um )?(teste|configuracao)|no meio d[oa] (teste|cadastro|configuracao|formulario)'
              || '|(estou|to|tou|tamos|estamos) (no teste|no periodo de teste|no cadastro|na configuracao|me cadastrando|testando|configurando)'
              || '|(estou|to|tou|tamos|estamos) (preenchendo (o |a |os |as |meu |minha )?(formulario|cadastro|dados|perguntas)|conectando (o |a |meu |minha )?(whats\w*|numero|qr\w*|agenda))'
              || '|(meu|nosso) teste gratis|no meu teste|(passo|etapa) [0-9]+|(escaneei|li) o qr\w*)\M')
  FROM (SELECT regexp_replace(ml.texto_plano(p_texto),
          -- O lugar de fora: "cadastro na prefeitura", "conta no banco", "formulário do convênio".
          '\m(cadastro|formulario|conta|teste|cadastrei|cadastramos|dados)s? (na|no|em|da|do|das|dos|com|pra|para|de) (?!(site|rxsync|painel|teste|sistema|plataforma|voces|pagina|clinica|consultorio|assistente|internet)\M)\S+'
          -- Testar ou configurar outra coisa: "testando outro sistema", "configurando o computador".
          || '|\m(testando|configurando) (o |a |os |as |um |uma |meu |minha |com )?(?!(o|a|os|as|um|uma|meu|minha|com|assistente|rxsync|whats\w*|agenda|robo|bot|ia|painel|teste|conta|numero|aqui|agora|ainda|hoje|desde|faz|ha|e|mas|la|por|ela|ele|isso|tudo)\M)\S+', ' ', 'g') AS t) x;
$fn$;
COMMENT ON FUNCTION ml.disse_que_comecou(text) IS 'A pessoa diz que já começou o cadastro, o teste ou a configuração (DEC-535); o de outro lugar ou de outro sistema não conta.';

CREATE OR REPLACE FUNCTION ml.comecou_na_rxsync(p_contato bigint)
RETURNS boolean
LANGUAGE sql STABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  -- Pelo banco: a clínica cliente (o papel 2), o cadastro do site ou um caso de clínica. O mini teste do site e o pedido de
  -- demonstração são de quem ainda não começou. Ou pelo que a própria pessoa disse nos últimos 14 dias.
  SELECT EXISTS (SELECT 1 FROM ml.contatos k WHERE k.id = p_contato AND k.papel_negocio = 2)
      OR EXISTS (SELECT 1 FROM ml.origens_do_contato o WHERE o.contato_id = p_contato AND o.marca = 'rxsync' AND o.evento IN ('ficha.iniciada', 'ficha.concluida'))
      OR EXISTS (SELECT 1 FROM ml.retomadas r WHERE r.contato_id = p_contato AND r.marca = 'rxsync'
                   AND r.gatilho IN ('ficha.iniciada', 'ficha.concluida', 'onboarding.parado', 'teste.acabando', 'whatsapp.caiu', 'cliente.golive'))
      OR EXISTS (SELECT 1 FROM ml.mensagens m WHERE m.contato_id = p_contato AND m.direcao = 'entrada' AND m.criada_em > now() - interval '14 days'
                   AND ml.disse_que_comecou(m.texto));
$fn$;
COMMENT ON FUNCTION ml.comecou_na_rxsync(bigint) IS 'A pessoa já começou o cadastro, o teste ou a configuração da RXSync (DEC-535)? Pelo banco ou pelo que ela disse; o mini teste do site e a demonstração não contam.';

CREATE OR REPLACE FUNCTION ml.sinal_de_ajuda(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN t ~ '\m(falar|conversar|atendimento|suporte) com (uma |um |alguma |algum )?(pessoa|humano|atendente|alguem|tecnico)\M|\m(alguem|uma pessoa) (pode|poderia|consegue) me (ligar|ajudar|atender)\M|\m(podem|voces podem|pode|poderia|poderiam) me (ligar|chamar)\M'
      OR t ~ '\m(alguem|uma pessoa|um atendente)\M.{0,20}\mme (atender|ligar)\M|\m(uma pessoa|um humano|gente|alguem) (de verdade|real|de carne e osso)\M' THEN 'quer_pessoa'
    -- Travou: o erro, o que não aparece, não chega ou não funciona, e o que ela não consegue fazer.
    WHEN erro ~ '\m(deu|da|dando|aparece\w*|apareceu|mostra) (um |uma |o |a )?(erro|falha)\M' AND erro !~ 'sem (nenhum )?(erro|falha)'
      OR t ~ '\mdeu ruim\M|\mnao (deu certo|funciona(?! (de |aos |no |nos )?(domingo|sabado|feriado|fim))|funcionou|ta funcionando|esta funcionando|conecta|conectou|carrega|carregou|salva|salvou)\M'
      OR t ~ '\mnao (aparece\w*|apareceu|chega|chegou|recebi|veio|entra|abre|abriu) (o |a |os |as |nenhum\w* |meu |minha |esse |essa )*(qr\w*|codigos?|botao|botoes|opcao|opcoes|tela|menu|link|campo|e-?mail|sms|senha|painel|pagina|formulario|site)\M|\mnao aparece nada\M'
      OR t ~ '\m(qr\w*( code)?|codigo|senha|link|tela|pagina|botao|painel|login|e-?mail|sms|formulario|site|aplicativo|app)\M( \w+){0,3} nao (aparece\w*|apareceu|chega|chegou|veio|entra|entrou|abre|abriu|vai|foi|aceita|aceitou|carrega|carregou)\M'
      OR t ~ '\m(assistente|robo|ela|ia|bot|teste)\M.{0,25}\mnao (respondeu|responde|esta respondendo|ta respondendo)\M|\m(travei|travou|ta travad[oa]|esta travad[oa]|empaquei|parei n[oa] (passo|etapa|parte|tela)|(ta|esta) (tudo|todo|toda) travad[oa])\M'
      OR t ~ '\m(continua|continuo|segue|sigo|ta|esta|fica) sem (funcionar|conectar|entrar|carregar|abrir|responder|aparecer|conseguir)\M|\mtentei\M(?! (ligar|falar|marcar|chamar)).{0,40}\m(e nada|nao (foi|vai|deu|consegui|funcionou))\M'
      OR t ~ '\m(qr\w*( code)?|codigo|link|senha|sessao)\M( \w+){0,2} (expirou|expirado|venceu|vencido|sumiu)\M'
      OR (t ~ '\mnao (estou |to |tou )?(consigo|conseguindo|consegui|conseguimos) (mais )?(conectar|conect\w*|entrar|acessar|avancar|passar|terminar|finalizar|concluir|configurar|salvar|cadastrar|criar|abrir|achar|encontrar|ler o|escanear|fazer (o|a|isso|funcionar)|colocar|ativar|ligar o|integrar|testar|preencher)\M'
          -- Falta de tempo não é travar: "não consigo testar hoje, amanhã eu faço".
          AND (NOT sem_tempo OR t ~ '\m(de jeito nenhum|de novo|toda hora|nem assim|desde)\M')) THEN 'travou'
    -- Já resolveu, não precisa ou está agradecendo: nada.
    WHEN t ~ '\mnao (preciso|precisa|precisamos|quero|queremos) (mais )?(de |da )?(sua |nenhuma )?ajuda\M'
      OR (t ~ '(?<!nao )\m(consegui|conseguimos|resolvi|resolvido|funcionou|deu certo)\M' AND t !~ '\m(mas|porem|so que|agora)\M' AND strpos(t, '?') = 0)
      OR (t ~ '\m(obrigad[oa]s?|valeu|agradec\w*)\M' AND t !~ '\m(preciso|pode|poderia|consegue|quero|queria|nao)\M' AND strpos(t, '?') = 0) THEN NULL
    WHEN t ~ ('\m(socorr?o+|help|me ajud(a|e|em)|(tem como|da pra|daria pra|alguem pra|alguem para) me ajudar|(pode|poderia|consegue|preciso de|precisava de|quero|queria|me da|da) (uma )?ajuda|preciso que (voce|vc|voces|vcs) (me )?(faca|facam|configur\w+)'
             || '|(faz|fazem|faca|configura|configuram|conecta) (isso |tudo )?(pra|para|por) mim|(voce|vc|voces|vcs) (faz|fazem|configuram?|conectam?) (pra|para|por) mim)\M')
      OR t ~ '\mnao (achei|acho|estou achando|to achando|encontrei|encontro) (o |a |essa |esse |nenhum\w* )?(menu|botao|opcao|tela|link|campo|codigo|qr\w*|painel|lugar)\M|\mcomo (que )?(se )?(faz|faco) (pra|para) (conect\w+|configur\w+|entrar|acessar|ativar|testar|preencher|mudar|colocar|criar)\M'
      OR t ~ '\mcomo (que )?(eu )?(faco|configuro|conecto|entro|acesso|preencho|ativo|mudo|coloco|testo)\M|\m(onde|aonde|em que lugar) (que )?(eu )?(clico|aperto|coloco|vejo|acho|encontro|entro|mudo|configuro|preencho|escaneio)\M'
      OR t ~ '\m(pode|poderia|podem|poderiam|consegue|conseguem|queria que|gostaria que) (alguem |voces? )?me ajud(ar|asse|assem)\M|\mnao (entendi|sei) (como(?! (te |lhe |vos )?(agradecer|retribuir))|o passo|essa parte|onde|o que (faco|fazer|coloco|colocar))\M' THEN 'pediu_ajuda' END
  FROM (SELECT regexp_replace(t, '\m(secretari[oa]|soci[oa]|marido|esposa|mulher|filh[oa]|irma|irmao|colega|equipe|recepcionista|funcionari[oa]|sobrinh[oa]|amig[oa]|ele|ela) (ja |sempre |que |tambem )*(vai |vao |pode |ficou de )?me ajud\w+', ' ', 'g') AS t,
               regexp_replace(t, '\mnao (me )?(deu|da|apareceu|aparece|mostrou|teve) (mais )?(nenhum |nenhuma |um |uma |o |a )?(erro|falha)\M', ' ', 'g') AS erro,
               t ~ '\m(vejo|faco|testo|olho|tento|abro|mexo|termino|configuro|entro|volto|respondo|te chamo|te falo)\M.{0,20}\m(a noite|amanha|mais tarde|depois|semana|outro dia|segunda|terca|quarta|quinta|sexta|sabado|domingo)\M'
                 OR t ~ '\m(a noite|amanha|mais tarde|depois|semana que vem|outro dia|segunda|terca|quarta|quinta|sexta|sabado|domingo)\M.{0,12}\m(eu )?(vejo|faco|testo|olho|tento|abro|mexo|termino|configuro|entro|volto|respondo|te chamo|te falo)\M'
                 OR t ~ '\mnao (estou |to )?(consigo|conseguindo) \w+( \w+)? (hoje|essa semana|esta semana|neste momento|no momento)\M' 
                 OR t ~ '\m(correria|sem tempo|ocupad[oa]|corrido|corrida)\M|\m(to|tou|estou|tava|estava|tamos|estamos|estavamos) (aqui )?(atendendo|em atendimento|em consulta|em reuniao|na rua|viajando|dirigindo|trabalhando|com paciente|com um paciente)\M' AS sem_tempo
        FROM (SELECT ml.texto_plano(p_texto) AS t) x) y;
$fn$;
COMMENT ON FUNCTION ml.sinal_de_ajuda(text) IS 'O pedido de ajuda pelo texto (DEC-535): quer uma pessoa, travou ou pediu ajuda; vazio, nada disso. Só vale para quem já começou (ml.ajuda_na_rxsync).';

CREATE OR REPLACE FUNCTION ml.passo_da_ajuda(p_texto text)
RETURNS text
LANGUAGE sql IMMUTABLE
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
  SELECT CASE
    WHEN t ~ '\m(qr ?code|qr|conectar|conecta|conectou|conexao|parear|codigo de pareamento|whats\w*|zap)\M' THEN 'whatsapp'
    WHEN t ~ '\m(agenda|agendas|google agenda|horarios?|calendario|reservio|iclinic)\M' THEN 'agenda'
    WHEN t ~ '\m(pagamento|pagar|cartao|boleto|pix|fatura)\M' THEN 'pagamento'
    WHEN t ~ '\m(formulario|perguntas do formulario)\M' THEN 'formulario'
    WHEN t ~ '\m(cadastro|cadastrar|cnpj|cpf)\M' THEN 'cadastro'
    WHEN t ~ '\m(senha|login|minha conta|criar (a )?conta|codigo de acesso|entrar na conta)\M' THEN 'conta'
    WHEN t ~ '\m(testar|teste|assistente|robo|bot)\M' THEN 'teste'
    WHEN t ~ '\m(painel|menu|tela|ajustes|configurar|configuracao)\M' THEN 'painel'
    ELSE 'outro' END
  FROM (SELECT ml.texto_plano(p_texto) AS t) x;
$fn$;
COMMENT ON FUNCTION ml.passo_da_ajuda(text) IS 'O passo do teste ou da configuração de que o texto fala (DEC-535), da lista fixa; sem achar, outro.';

CREATE OR REPLACE FUNCTION ml.ajuda_na_rxsync(p_contato bigint, p_mensagem bigint, p_ajuda text, p_passo text, p_outro_aviso text DEFAULT '', p_outro_detalhe text DEFAULT '')
RETURNS jsonb
LANGUAGE plpgsql
SET search_path = ml, pg_catalog, pg_temp
AS $fn$
DECLARE
  k ml.contatos; m ml.mensagens; a ml.ajudas_avisadas; v_texto text; v_ia text; v_txt text; v_sinal text; v_passo text;
  v_comecou boolean; v_piorou boolean := false; v_outro boolean; v_hoje integer;
  c_nada CONSTANT jsonb := '{"avisar": false}';
BEGIN
  -- Só na resposta a uma mensagem da pessoa; uma por vez por contato, para duas respostas juntas não avisarem duas vezes.
  IF p_mensagem IS NULL OR NOT ml.ajuda_vale(p_contato) THEN RETURN c_nada; END IF;
  SELECT * INTO k FROM ml.contatos WHERE id = p_contato FOR UPDATE;
  SELECT * INTO m FROM ml.mensagens WHERE id = p_mensagem AND contato_id = p_contato AND direcao = 'entrada';
  IF k.id IS NULL OR m.id IS NULL OR k.estado = 'saiu' OR m.automatica IS NOT NULL THEN RETURN c_nada; END IF;
  -- O que ela escreveu desde a última mensagem da Maria (os pedaços seguidos contam juntos).
  SELECT string_agg(x.texto, ' ' ORDER BY x.id) INTO v_texto FROM ml.mensagens x
  WHERE x.contato_id = p_contato AND x.direcao = 'entrada' AND x.id <= p_mensagem AND x.texto IS NOT NULL AND x.criada_em > m.criada_em - interval '1 hour'
    AND x.id > COALESCE((SELECT max(s.id) FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada' AND s.id < p_mensagem), 0);
  v_texto := COALESCE(v_texto, m.texto, '');
  v_comecou := ml.comecou_na_rxsync(p_contato);
  v_ia := CASE WHEN p_ajuda IN ('pediu_ajuda', 'travou', 'quer_pessoa') THEN p_ajuda END;
  v_txt := ml.sinal_de_ajuda(v_texto);
  -- Não entendeu duas vezes em um dia: travou.
  IF v_comecou AND ml.texto_plano(v_texto) ~ '\mnao (entendi|to entendendo|estou entendendo)\M'
     AND (SELECT count(*) FROM ml.mensagens x WHERE x.contato_id = p_contato AND x.direcao = 'entrada' AND x.id <= p_mensagem
            AND x.criada_em > m.criada_em - interval '1 day' AND ml.texto_plano(x.texto) ~ '\mnao (entendi|to entendendo|estou entendendo)\M') >= 2 THEN
    v_txt := CASE WHEN v_txt = 'quer_pessoa' THEN v_txt ELSE 'travou' END;
  END IF;
  -- Quem ainda não começou não conta, também quando a IA marca que travou ou que quer uma pessoa: o lead frio e quem escreve à
  -- secretária têm os avisos deles.
  IF NOT v_comecou THEN RETURN c_nada; END IF;
  -- A dúvida de preço ou de integração não é pedido de ajuda, mesmo que a IA marque e a pessoa já tenha começado.
  IF v_txt IS NULL AND v_ia = 'pediu_ajuda'
     AND ml.texto_plano(v_texto) ~ '\m(preco|valor|quanto (custa|fica|e)|plano|planos|mensalidade|integra\w*|contratar|desconto)\M' THEN RETURN c_nada; END IF;
  -- Vale o sinal mais forte dos dois.
  v_sinal := CASE WHEN 'quer_pessoa' IN (v_ia, v_txt) THEN 'quer_pessoa' WHEN 'travou' IN (v_ia, v_txt) THEN 'travou' ELSE COALESCE(v_ia, v_txt) END;
  IF v_sinal IS NULL THEN RETURN c_nada; END IF;
  v_passo := CASE WHEN p_passo IN ('cadastro', 'conta', 'formulario', 'whatsapp', 'agenda', 'teste', 'painel', 'pagamento') THEN p_passo ELSE ml.passo_da_ajuda(v_texto) END;
  -- O teto por pessoa: um aviso por dia, e mais um só se piorou. Num dia novo, quem trava ou pede uma pessoa avisa, mesmo com o
  -- assunto já avisado; só o "pediu ajuda" do mesmo passo, avisado nos últimos 7 dias, não volta.
  SELECT * INTO a FROM ml.ajudas_avisadas x WHERE x.contato_id = p_contato AND x.avisada_em > now() - interval '7 days' ORDER BY x.id DESC LIMIT 1;
  IF a.id IS NOT NULL THEN
    IF a.mensagem_id >= p_mensagem THEN RETURN c_nada; END IF;
    v_hoje := (SELECT count(*) FROM ml.ajudas_avisadas x WHERE x.contato_id = p_contato
               AND (x.avisada_em AT TIME ZONE 'America/Sao_Paulo')::date = (now() AT TIME ZONE 'America/Sao_Paulo')::date);
    IF v_hoje >= 2 THEN RETURN c_nada; END IF;
    IF v_hoje = 1 THEN
      -- Piorou: agora pediu uma pessoa, ou travou depois de a Maria responder ao último aviso.
      v_piorou := (v_sinal = 'quer_pessoa' AND a.sinal <> 'quer_pessoa')
        OR (v_sinal = 'travou' AND EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.estado = 'enviada'
                                           AND s.id > a.mensagem_id AND s.id < p_mensagem));
      IF NOT v_piorou THEN RETURN c_nada; END IF;
    ELSIF v_sinal = 'pediu_ajuda' AND EXISTS (SELECT 1 FROM ml.ajudas_avisadas x WHERE x.contato_id = p_contato AND x.avisada_em > now() - interval '7 days'
                                              AND x.passo = v_passo) THEN
      RETURN c_nada;
    END IF;
  END IF;
  INSERT INTO ml.ajudas_avisadas (contato_id, passo, sinal, piorou, mensagem_id) VALUES (p_contato, v_passo, v_sinal, v_piorou, p_mensagem);
  -- Ela não soube responder, e o Jean já recebe a pergunta ou a retida desta mesma mensagem na hora: um aviso só.
  v_outro := p_outro_aviso IN ('precisa_do_jean', 'pergunta_ao_jean', 'resposta_retida', 'revisora_reteve', 'saida_retida')
             AND ml.aviso_vai_agora(p_outro_aviso, k.missao_id) AND NOT ml.aviso_para_o_resumo(p_outro_aviso, k.missao_id, p_outro_detalhe);
  IF v_outro THEN RETURN jsonb_build_object('avisar', false, 'motivo', 'ja_vai_outro_aviso'); END IF;
  RETURN jsonb_build_object('avisar', true, 'missao_id', k.missao_id, 'detalhe', jsonb_strip_nulls(jsonb_build_object(
    'contato', k.id, 'marca', 'RXSync',
    'nome', NULLIF(CASE WHEN k.tipo = 'empresa' THEN left(COALESCE(ml.frase_limpa(k.nome, 60), ''), 60)
                        ELSE left(COALESCE(split_part(ml.frase_limpa(k.nome, 60), ' ', 1), ''), 30) END, ''),
    'final', NULLIF(right(regexp_replace(COALESCE(k.numero, ''), '[^0-9]', '', 'g'), 4), ''),
    'passo', CASE WHEN v_passo = 'outro' AND v_piorou THEN a.passo ELSE v_passo END, 'sinal', v_sinal, 'piorou', v_piorou,
    'frase', NULLIF(ml.frase_limpa(v_texto, 200), ''),
    -- A resposta dela a esta mensagem está na fila ou já saiu.
    'ajudando', EXISTS (SELECT 1 FROM ml.mensagens s WHERE s.contato_id = p_contato AND s.direcao = 'saida' AND s.id > p_mensagem
                        AND s.estado IN ('na_fila', 'enviando', 'enviada'))))::text);
END
$fn$;
COMMENT ON FUNCTION ml.ajuda_na_rxsync(bigint, bigint, text, text, text, text) IS 'Workflow 21, depois de gravar a resposta: alguém em teste ou configurando a RXSync pediu ajuda ou travou (DEC-535, trava 166)? Pelo que a IA marcou e pelo texto; um aviso por pessoa por assunto e por dia, um segundo só se piorar, e nenhum quando a pergunta ao Jean já vai. Não pausa nem escala.';

REVOKE ALL ON FUNCTION ml.ajuda_vale(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.disse_que_comecou(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.comecou_na_rxsync(bigint) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.sinal_de_ajuda(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.passo_da_ajuda(text) FROM PUBLIC;
REVOKE ALL ON FUNCTION ml.ajuda_na_rxsync(bigint, bigint, text, text, text, text) FROM PUBLIC;
