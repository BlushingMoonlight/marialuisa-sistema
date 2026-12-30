# A cópia do banco e a volta

Uma cópia do banco `ml` e do banco do n8n **a cada 2 dias**, feita pelo contêiner `maria-copia`, ao lado do Postgres (DEC-624 e DEC-625). Para o
orquestrador, que liga e volta. **O contêiner liga na mudança para o projeto `maria` do Dokploy**, junto do Compose novo; até lá, vale só o
backup da VPS da Hostinger (DEC-067), e nada avisa.

O código é o [`instalacao/copia.sh`](../instalacao/copia.sh), o `sql/359` e o `sql/360`. Os testes: `testes/banco/359` e
`testes/n8n/copia_do_banco.mjs`, na CI, e, com o Docker de verdade, `bash testes/copia/docker.sh`, à mão, quando o `copia.sh`, o trecho ou a
imagem mudar.

## Como funciona

```mermaid
flowchart LR
  D[Compose do Dokploy: o trecho da cópia] -->|traz o copia.sh| S[maria-copia, de hora em hora]
  S -->|pg_dump, pela rede interna| R[(maria-banco)]
  S -->|a cada hora| L[saidas.json: quem saiu e quem foi esquecido]
  S -->|a cada 2 dias| C[ml-AAAAMMDD.dump e n8n-AAAAMMDD.dump]
  C --> V[(volume maria-copias)]
  L --> V
  C -->|cada cópia, uma vez| T[a prova: volta num banco à parte, que sai em seguida]
  S -->|sinal, boa, falha, prova| B[(ml.copia_banco)]
  W[01, de hora em hora] -->|ml.vigiar_copia| B
  W -->|atrasou, parou ou a prova falhou| A[30: e-mail de emergência ao Jean, uma vez, e outra na volta]
```

- **Quando:** a tarefa roda de hora em hora e só copia quando a última cópia é de 2 dias atrás. A que falhou tenta de novo na hora seguinte. O
  dia é o de Brasília.
- **O que entra:** o banco `ml` inteiro, menos a foto que espera a resposta (trava 44), e o do n8n sem as execuções.
- **Cópia boa:** o arquivo só ganha o nome de cópia depois de terminar e de ser lido inteiro. Precisa sobrar no disco o tamanho dos bancos e
  mais 2 GB; sem isso, nem a cópia nem a volta começam.
- **A prova da volta:** cada cópia nova volta uma vez num banco à parte, com tudo o que a volta de verdade faz, e o banco sai na hora.
- **O log** do contêiner só tem o resultado e as contagens. O erro do Postgres, que pode citar uma linha do banco, fica de fora; para vê-lo,
  `sh /copia.sh` no terminal do `maria-copia`.
- **Sem atrapalhar:** até meia CPU e 256 MB. Se ele falha ou para, o Postgres e o n8n seguem.

## O aviso

É um alarme como os outros (travas 83 e 167): pelo 01 e pelo 30, só pelo e-mail de emergência (DEC-626), uma vez, e outra quando fica em dia. Sai das 8h às 21h.

| O que aconteceu | O que o Jean recebe |
| --- | --- |
| A última cópia boa passou de 60 horas | Atrasada, com o motivo (espaço, a parte que não terminou) |
| 6 horas sem sinal do contêiner | A cópia parou de rodar |
| A prova da volta falhou | A cópia pode não voltar; vale até uma prova passar |
| Um banco usado numa volta ficou mais de 7 dias | Ele precisa ser apagado |

**Antes da primeira cópia boa, nada avisa.** Por isso, ao ligar, a primeira se confere no log.

## Dado de terceiro: onde fica e por quanto tempo

- **Onde:** só no volume `maria-copias`, no servidor dela, em São Paulo. Os arquivos (0600) e a pasta (0700) são só do root. Não vai a mais
  ninguém: nenhum fornecedor, conta ou lugar novo.
- **O que tem:** o mesmo do banco: o nome, o número, as conversas e o CRM dos contatos.
- **Por quanto tempo:** 8 dias, contados pelo nome do arquivo, mesmo que a cópia nova falhe. O backup da VPS leva o volume junto e o guarda por
  até 20 dias: o que foi apagado do banco sai de toda cópia em até 28 dias.
- **A `saidas.json`** é refeita de hora em hora e só tem números embaralhados e, na lista "Números que ela não responde", o final e o rótulo.
- **A página de privacidade não muda:** o site da AVX já diz que as cópias de segurança do servidor dela guardam o que foi apagado só até serem
  substituídas pelas seguintes. No registro de cada contato ([`juridico/LEIA-ME.md`](juridico/LEIA-ME.md)), a linha da cópia está lá.

## Quem saiu ou foi esquecido não volta

A volta refaz, antes de o banco ser usado (`ml.copia_voltar`, que recusa rodar no banco de verdade):

- **quem pediu para sair, quem disse não e a lista "Números que ela não responde":** o que está na cópia e o que está no banco de agora somam. Quem
  saiu fica como "saiu", e quem disse não depois da cópia não recebe retorno;
- **quem foi esquecido depois da cópia,** pelo Jean ou por um negócio: é esquecido de novo, inteiro, também na fila do lead
  novo e nos eventos dos negócios. Pelo código da clínica, só quando ninguém mais o tem. Quem foi esquecido antes e voltou a escrever
  antes da cópia fica com a conversa nova;
- **o "parar tudo" vem ligado** (trava 13), e **a fila da hora da cópia é descartada**, porque pode já ter saído. O lote que esperava o ok do Jean
  fica, e só sai com ele.

A lista vem do banco de agora; se ele não responde, da `saidas.json`, de até 1 hora antes. O que sai por prazo sai de novo na limpeza da madrugada.

## Ligar, mudar e desfazer

O trecho é o [`instalacao/copia.compose.yml`](../instalacao/copia.compose.yml), gerado do `copia.sh` por `node scripts/copia_compose.mjs --gravar`.

**Ligar:** só com o `sql/359` e o `sql/360` já publicados.

1. No Compose do serviço `n8n` do projeto `maria`, o trecho vai antes da linha `volumes:` do fim, e `maria-copias:` entra embaixo dela. "Save" e
   "Deploy". O Compose limpo da mudança já vem assim.
2. No log do `maria-copia`, em poucos minutos: "Cópia feita e lida" e "A volta funciona".

**Mudou o `copia.sh`:** troque o trecho inteiro, do COMEÇO ao FIM, e "Deploy". Só o `maria-copia` é recriado. Quando o Postgres mudar de versão, a
imagem do trecho acompanha a do `maria-banco`.

**Desfazer:** no terminal do `maria-copia`, `rm -f /copias/*.dump /copias/saidas.json /copias/.prova` (sem a tarefa, ninguém apaga no prazo); no do
`maria-banco`, `DELETE FROM ml.copia_banco;` no banco `ml`, para o 01 não avisar que ela parou. Depois, tire o trecho e o `maria-copias:`, e
"Deploy".

**Nunca** ligue o "Web Server Backup" nem o "Volume Backups" do Dokploy para fora sem uma decisão: seria dado de terceiro noutro fornecedor.

**É uma adaptação:** o conector do Dokploy não tem tarefas agendadas. Quando tiver, o jeito oficial é a tarefa agendada dele com o mesmo `copia.sh`.

## Voltar uma cópia

Nunca às pressas: o orquestrador, com o Jean avisado, nesta ordem. `sh …` é no terminal do `maria-copia`, sem Deploy no meio.

1. O Jean manda "para tudo", se ela ainda responde.
2. `sh /copia.sh listar`: as cópias que existem.
3. `sh /copia.sh voltar` (ou `voltar 20270131`): põe a cópia num banco novo e mostra os números dela e os de agora. O atual não muda. Se aparecer
   "ATENÇÃO", o banco atual tem uma permissão ou um ajuste que não veio: refaça antes de seguir.
4. `sh /copia.sh usar ml_volta_…`, com o nome que apareceu. O n8n reconecta sozinho, com a mesma credencial, e o banco de antes fica guardado como
   `ml_antes_…`. Se alguém pediu para sair ou foi esquecido depois do passo 3, a troca recusa: repita o passo 3. O mesmo vale para usar de novo
   um `ml_antes_…`.
5. No GitHub, rode a Action "Publicar no banco e no n8n": entram os SQL e os manuais que vieram depois da cópia.
6. Confira o que se perdeu (abaixo). No Projeto, a "Ler estado": as missões, os lotes e as promessas.
7. O Jean manda "volta" (o "parar tudo" desligado).
8. Conferido, em até 7 dias: `sh /copia.sh apagar ml_antes_…`. É ele que mostra o que entrou depois da cópia.

**O banco do n8n** só volta se ele se perder: com o n8n parado, `pg_restore` do `n8n-AAAAMMDD.dump` num banco novo. As credenciais só abrem com a mesma
`N8N_ENCRYPTION_KEY`. Os workflows estão também no git.

**Num Postgres novo**, crie antes o `ml_n8n`, o `ml_leitura` e o `ml_consulta` ([`fase2/plano.md`](fase2/plano.md), passo 1.1).

## O que a volta não resolve

- O que entrou depois da cópia se perde: até 2 dias de conversa, de leads e de andamento. A conversa segurada, a missão pausada, o ajuste ligado ou
  desligado e o que o Jean aprovou nesse tempo voltam ao que eram: confira e refaça.
- Quem só recebeu a despedida da Maria depois da cópia, sem ter dito não, pode ter o retorno de volta.
- O lead ou o evento de quem foi esquecido, guardado só pelo código da clínica que outra pessoa também tem, fica: o primeiro nome e a frase, por até
  30 dias. Nada é mandado a ela.
- O lembrete ou o recado marcado que já tinha saído pode sair de novo: confira antes do passo 7.
- O preço, o conhecimento e a situação das clínicas são da RXSync, que não volta junto; a Maria pergunta de novo.
- A Evolution fica de fora: a sessão antiga do WhatsApp pode pedir o QR. Vale o backup da VPS.
- **A cópia mora no mesmo servidor.** Perdida a máquina inteira, vale o backup da Hostinger, e quem pediu para sair depois dele se perde (o risco da
  DEC-067).
