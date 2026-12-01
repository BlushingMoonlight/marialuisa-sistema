# Questões abertas

O que falta o Jean decidir, juntado de todos os documentos. Para o Jean ler no iPad e para quem trabalha neste
repositório saber o que ainda não está decidido.

Como funciona:

- cada questão tem um número (`Q-NNN`), os documentos de onde veio e uma sugestão;
- quando o Jean responde, a resposta vira uma decisão (`DEC-NNN` em [decisoes.md](decisoes.md)) e a questão passa para
  "Respondidas", no mesmo PR;
- o índice das fases é a Issue "Fase 1 — índice".

Próximo número livre: **Q-028**.

## Em aberto

As Q-016 a Q-025 foram respondidas pelo Jean em 01/12/2026. Ao aplicar as respostas, surgiram duas.

### Q-026 — Como a chave do Resend chega ao n8n sem passar pelo chat

(plano da Fase 2, passo 1.7; DEC-046 e DEC-036) O orquestrador cria a chave só de envio na construção, mas o Resend
mostra o valor da chave uma vez só, na resposta de quem a cria: criada pelo conector, ela apareceria na conversa do
orquestrador, e a DEC-036 diz que nenhuma chave passa pelo chat.

**Sugestão:** o Jean cria a chave no painel do Resend pelo iPad (API Keys › Create API Key, permissão "Sending access",
domínio `duartecavalheiro.com`), cola direto na credencial do n8n e guarda no Bitwarden; o orquestrador só confere pelo
conector que a chave existe, com a permissão e o domínio certos. Se o Jean preferir que o orquestrador crie, a chave
passa pelo chat uma vez e fica registrada como exceção à DEC-036, com troca da chave marcada para depois dos testes.

### Q-027 — Os dados das conversas na OpenAI: retenção e transferência internacional

(DEC-051) As conversas são de terceiros (fornecedores, às vezes pessoas físicas) e passam pela API da OpenAI, fora do
Brasil. Pela política padrão da API, a OpenAI pode guardar o que recebe por um tempo para monitorar abuso; a retenção
zero depende de pedido aprovado. Conferir os termos do dia na construção.

**Sugestão:** pedir a retenção zero na conta dela, se a OpenAI aceitar para esse uso; registrar a transferência
internacional e a base legal no registro de tratamento (tarefa jurídica do Jean, como as do Toada); e mandar à API só a
conversa e o manual, nunca dados do Jean nem o número do contato.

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
