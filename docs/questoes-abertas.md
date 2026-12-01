# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-030**.

## Em aberto

As Q-016 a Q-025 foram respondidas pelo Jean em 01/12/2026. Ao aplicar as respostas, surgiram quatro.

### Q-026 — Como a chave do Resend chega ao n8n sem passar pelo chat

(plano da Fase 2, passo 1.7; DEC-046 e DEC-036) O orquestrador cria a chave só de envio na construção (DEC-046). O
Resend mostra o valor da chave uma vez só, na resposta de quem a cria, e o orquestrador não tem como gravar uma
credencial no n8n: a chave teria de passar pelo chat para chegar ao Jean, contra a DEC-036.

**Sugestão:** registrar como exceção à DEC-036, só para essa chave (só de envio, restrita a um domínio): o orquestrador
cria, passa ao Jean uma vez, o Jean cola na credencial do n8n e no Bitwarden, e a chave é trocada depois dos testes do
passo 6, pelo mesmo caminho, com a antiga apagada no Resend.

### Q-027 — Os dados das conversas na OpenAI: retenção e transferência internacional

(DEC-051) As conversas são de terceiros (fornecedores, às vezes pessoas físicas) e passam pela API da OpenAI, fora do
Brasil. Pela política padrão da API, a OpenAI pode guardar o que recebe por um tempo para monitorar abuso; a retenção
zero depende de pedido aprovado. Conferir os termos do dia na construção.

**Sugestão:** pedir a retenção zero na conta dela, se a OpenAI aceitar para esse uso; registrar a transferência
internacional e a base legal no registro de tratamento (tarefa jurídica do Jean, como as do Toada); e mandar à API só a
conversa e o manual, nunca dados do Jean nem o número do contato.

### Q-028 — Os segredos que o código lê, agora que o conector escreve

(DEC-050, DEC-044) Com as variáveis do servidor abertas ao código (DEC-050) e as ferramentas de escrita liberadas no
Projeto (DEC-044), um workflow criado ou editado a partir de um texto manipulado pode ler a chave que abre todas as credenciais
do n8n e mandá-la para fora antes de o vigia passar (até 1 hora). A aprovação do Jean a cada uso (trava 25) e o vigia
(DEC-054) diminuem o risco, mas não o tiram.

**Sugestão:** um serviço pequeno à parte, no projeto `ml` do Dokploy, só com as três variáveis (a chave do HMAC e os
contatos do Jean), que o n8n chama pela rede interna; o n8n volta a bloquear as variáveis do servidor
(`N8N_BLOCK_ENV_ACCESS_IN_NODE=true`) e a chave que abre as credenciais deixa de estar ao alcance do código. Custa um
serviço a mais para manter. Se o Jean preferir manter a DEC-050, o risco somado fica escrito como aceito.

### Q-029 — As outras ferramentas de escrita do conector do n8n

(DEC-044) O Jean liberou criar, editar e publicar workflow. O conector "n8n Maria Luísa" também tem: rodar e testar
workflow (o "rodar" é como os 6 comandos são chamados), arquivar, restaurar versão, despublicar e as tabelas de dados
do n8n (criar, mudar colunas, gravar linhas).

**Sugestão:** rodar fica, mas só nos 6 comandos (os únicos expostos); testar, arquivar e restaurar versão ficam com
aprovação a cada uso, como as liberadas; despublicar fica livre (só desliga); as tabelas de dados do n8n ficam
desligadas no app, porque o estado mora no Supabase e não nas tabelas do n8n.

## Respondidas

- Q-001 → DEC-017 (a personalidade)
- Q-002 → DEC-018 (o que ela diz do Jean)
- Q-003 → DEC-019 (o que ela pode prometer)
- Q-004 → DEC-020 (sem limite fixo de envio)
- Q-005 → DEC-021 (a IA das conversas)
- Q-006 → DEC-022 (o Supabase)
- Q-007 → DEC-023 (os avisos)
- Q-008 → DEC-024 (o "Não me Ligue")
- Q-009 → DEC-025 (quanto tempo guardar)
- Q-010 → DEC-026 (o horário)
- Q-011 → DEC-027 (o chip)
- Q-012 → DEC-028 (o 6º comando)
- Q-013 → DEC-029 (os padrões da missão)
- Q-014 → DEC-030 (as fases)
- Q-015 → DEC-032 ("é pra quem?")
- Q-016 → DEC-042 (o gatilho: o primeiro SQL do Toada)
- Q-017 → DEC-043 (o Projeto lê pelo Supabase só de leitura)
- Q-018 → DEC-044 (os conectores no Projeto)
- Q-019 → DEC-046 (o e-mail de reserva)
- Q-020 → DEC-047 (o segredo do webhook)
- Q-021 → DEC-048 (a Evolution v2.3.8)
- Q-022 → DEC-049 (os testes com o segundo número do Jean)
- Q-023 → DEC-044 (as ferramentas de escrita liberadas)
- Q-024 → DEC-050 (os segredos em variáveis do Dokploy)
- Q-025 → DEC-051 (a OpenAI para tudo no n8n)

## Fontes

- Injeção de instruções (DEC-045), consultadas em 01/12/2026: [OWASP, LLM Prompt Injection Prevention Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/LLM_Prompt_Injection_Prevention_Cheat_Sheet.html);
  [OWASP, AI Agent Security Cheat Sheet](https://cheatsheetseries.owasp.org/cheatsheets/AI_Agent_Security_Cheat_Sheet.html);
  [Simon Willison, The lethal trifecta for AI agents (16/06/2025)](https://simonwillison.net/2025/Jun/16/the-lethal-trifecta/);
  [Beurer-Kellner e outros, Design Patterns for Securing LLM Agents against Prompt Injections (arXiv 2506.08837)](https://arxiv.org/abs/2506.08837).
- A Evolution (DEC-048), consultada em 01/12/2026: [as versões no GitHub](https://github.com/evolution-foundation/evolution-api/releases).
- Os modelos da OpenAI (DEC-052), consultados em 01/12/2026: [a página de modelos](https://developers.openai.com/api/docs/models).

- Lei 17.334/2021 e o "Não me Ligue" com WhatsApp e SMS (DEC-024): [Teletime, 12/03/2021](https://teletime.com.br/12/03/2021/lei-estadual-inclui-sms-e-whatsapp-em-cadastro-nao-me-ligue-do-procon-sp/)
  e [Canaltech](https://canaltech.com.br/legislacao/procon-sp-amplia-lei-e-proibe-telemarketing-por-sms-ou-whatsapp-180681/),
  consultados em 01/12/2026.
