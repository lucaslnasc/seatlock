# SeatLock

Sistema de venda de ingressos com assento marcado. O cliente escolhe os lugares, eles ficam reservados por 10 minutos enquanto ele paga, e o sistema garante que o mesmo assento nunca seja vendido duas vezes, mesmo com vários clientes tentando comprar o mesmo lugar ao mesmo tempo. É um projeto de portfólio para estudar back-end com Spring Boot de ponta a ponta: domínio, concorrência, mensageria, testes e infraestrutura.

## Status

| Fase | Entrega | Status |
|---|---|---|
| 1 | Domínio, contrato da fase 2 e README | em andamento |
| 2 | API + Postgres + Redis + Flyway | planejada |
| 3 | Autenticação (JWT, perfis CUSTOMER/ADMIN) | planejada |
| 4 | Redis: cache e teste de carga concorrente | planejada |
| 5 | RabbitMQ + worker | planejada |
| 6 | Front + E2E (Playwright) | planejada |
| 7 | Docker Compose + CI completo | planejada |
| 8 | Kubernetes (cluster local) | planejada |
| 9 | Observabilidade | opcional |

## O problema e o princípio central

Na abertura de vendas de um show, muitos clientes clicam no mesmo assento quase no mesmo instante. Sem controle, dois deles podem pagar pelo mesmo lugar. O SeatLock resolve isso com duas camadas, cada uma com um papel:

> **O Redis organiza a disputa e o Postgres garante a venda.**

- **Redis: trava com TTL.** Quando o cliente cria um pedido, cada assento escolhido é travado no Redis por 10 minutos, no esquema tudo ou nada: se um dos assentos já estiver com outra pessoa, nenhum é travado. Assim, quem chega depois descobre que o assento está ocupado já ao criar o pedido, e não só na hora de pagar, sem precisar segurar um lock no banco durante os 10 minutos da reserva. Se o cliente cancelar, as travas são liberadas na hora; se ele simplesmente não pagar, o TTL libera os assentos sozinho. Essa camada cuida da experiência do usuário.
- **Postgres: constraint `UNIQUE (showtime_id, seat_id)` em `tickets`.** O ingresso só é criado na confirmação do pagamento, e o banco não aceita dois ingressos para o mesmo assento na mesma sessão. Essa é a garantia final.

**E se algo der errado com o Redis?** A garantia do sistema é que **nunca existe venda duplicada**. Ela não depende do Redis:

- **O Redis perde as travas** (reiniciou, ou o TTL venceu durante o pagamento): dois clientes podem chegar ao pagamento com o mesmo assento. Só um consegue gravar o ingresso; o outro recebe um erro em vez de um ingresso duplicado.
- **O Redis está fora do ar:** não dá para travar os assentos, então nenhum pedido novo é criado até ele voltar. A venda para, mas nada é vendido errado.

O Redis torna a disputa organizada e rápida; a correção da venda fica com o banco.

## Arquitetura

Arquitetura alvo (RabbitMQ e worker entram na fase 5).

```mermaid
flowchart LR
    web["web<br/>Next.js"] -->|"HTTP /api/v1"| api["api<br/>Spring Boot"]
    api -->|"pedidos, ingressos, catálogo"| pg[("PostgreSQL")]
    api -->|"travas de assento, TTL 10 min"| redis[("Redis")]
    api -->|"evento pedido.confirmado"| mq[["RabbitMQ"]]
    mq --> worker["worker<br/>Spring Boot"]
    worker -->|"e-mail com o ingresso"| cliente(["Cliente"])
```

## Fluxo do pedido

### Estados

```mermaid
stateDiagram-v2
    [*] --> PENDING: cliente cria o pedido
    PENDING --> CONFIRMED: pagamento antes de expires_at
    PENDING --> CANCELLED: cliente cancela
    PENDING --> EXPIRED: passou expires_at
    CONFIRMED --> [*]
    CANCELLED --> [*]
    EXPIRED --> [*]
```

CANCELLED e EXPIRED liberam as travas. CONFIRMED cria os ingressos na mesma transação.

### Criação do pedido

```mermaid
sequenceDiagram
    actor C as Cliente
    participant API as api
    participant PG as PostgreSQL
    participant R as Redis
 
    C->>API: POST /api/v1/orders
    API->>API: valida o corpo (RN02)
    API->>PG: sessão, preços, assentos, pendente, limite, vendidos
    alt alguma regra falha
        API-->>C: 404, 409 ou 422 (Problem Details)
    else tudo certo
        API->>R: trava todos os assentos, tudo ou nada, TTL 10 min
        alt algum assento já travado
            R-->>API: nenhum assento travado
            API-->>C: 409 SEAT_UNAVAILABLE
        else todos travados
            API->>PG: grava o pedido PENDING
            alt índice da RN14 recusa (corrida)
                API->>R: libera as travas
                API-->>C: 409 PENDING_ORDER_EXISTS
            else gravado
                API-->>C: 201 Created
            end
        end
    end
```

O Redis fica por último para não travar assentos de um pedido que vai falhar. A ordem completa das validações está no [contrato da fase 2](docs/fase-2-contrato-e-testes.md).

## Stack

- **API e worker:** Java 25, Spring Boot 4, Maven. Ecossistema maduro para APIs com transações, segurança e integração com banco e mensageria.
- **Front:** Next.js + TypeScript. Tipagem no cliente, na mesma linguagem que já uso; os detalhes do front são definidos na fase 6.
- **Dados:** PostgreSQL + Flyway. Constraints e índices únicos parciais garantem as regras sob concorrência; o Flyway versiona o schema junto com o código.
- **Trava e cache:** Redis. Operações atômicas e expiração por TTL, que é exatamente o comportamento de uma reserva temporária.
- **Mensageria:** RabbitMQ. Tira o e-mail e a emissão do ingresso da requisição: o cliente não espera pelo envio, e uma falha no e-mail não desfaz a compra.
- **Testes:** JUnit 5, Testcontainers, Playwright. As regras são testadas contra Postgres e Redis reais em containers, sem banco em memória que se comporta diferente do de produção.
- **CI:** GitHub Actions. A partir da fase 2, cada push vai rodar os testes, incluindo os de integração com Testcontainers.

## Estrutura do repositório

```
api/      API REST (Spring Boot, módulos identity, catalog e ordering)
worker/   consumidor de eventos: ingresso e e-mail (fase 5)
web/      front-end (Next.js, fase 6)
infra/    Compose e manifests de infraestrutura
docs/     domínio, contratos e ADRs
```

## Decisões

- **Monólito modular, sem microserviços.** Um deploy da API com módulos `identity`, `catalog` e `ordering`, que se referenciam apenas por id. A partir da fase 2, o Spring Modulith vai verificar essas fronteiras num teste, para que uma violação quebre o build.
- **Regras críticas garantidas pelo banco.** Além da constraint dos ingressos, um índice único parcial impede dois pedidos pendentes do mesmo cliente na mesma sessão (RN14). O código dá a mensagem de erro clara; o banco segura a regra quando duas requisições chegam juntas.
- **Redis atrás da interface `SeatHold`.** O caso de uso de pedido não conhece o Redis. Nos testes unitários entra uma implementação falsa; nos de integração, o Redis real via Testcontainers.
- **Usuário atual atrás da interface `CurrentUser`.** Na fase 2, o cliente é identificado por um header provisório; na fase 3, pelo JWT. Só a implementação da interface muda: nenhum controller ou service de pedido é alterado.
- **Critério para 409 e 422.** 409 quando o pedido é válido mas conflita com o estado atual (assento ocupado, pedido pendente, transição inválida); 422 quando viola uma regra independentemente do estado (limites, assento de outro local, vendas encerradas).
- **Máquina de estados na entidade.** As transições (`confirm`, `cancel`, `expire`) são métodos de `Order` que validam o estado atual. Nenhum service consegue pular um estado, e a regra é testável sem Spring nem banco.
- **Lock otimista no pedido.** O campo `version` resolve a corrida entre o cliente pagando e o job expirando o mesmo pedido.
- **Tempo via `Clock` injetado.** Expiração e "vendas encerradas" são testadas controlando o relógio, sem esperar 10 minutos.
- **Dinheiro em centavos (`long`)**, sem erro de arredondamento. O preço é copiado para o item do pedido no momento da compra.
- **`Showtime` em vez de `Session`** para "sessão", porque `Session` colide com a sessão HTTP e com a do Hibernate.

Detalhes e alternativas consideradas:

- Decisões iniciais (D1–D8): [domínio e planejamento](docs/dominio-e-planejamento.md#8-decisões)
- Decisões seguintes: [docs/adr/](docs/adr/)

## Como rodar

Disponível a partir da fase 2, com `compose.yaml` (Postgres e Redis) e Docker Desktop.

## Documentação

- [Domínio e planejamento](docs/dominio-e-planejamento.md): escopo, regras de negócio, entidades, estados e decisões
- [Fase 2: contrato da API e testes](docs/fase-2-contrato-e-testes.md): endpoints, erros, matriz de regras × testes e seed
 
