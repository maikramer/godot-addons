# Godot Fauna

Extensão para Godot 4.8 que interpreta os cérebros Noetic 0.0.5 com uma GDExtension C++20 e uma interface GDScript em 2D ou 3D. A compilação fornecida é para Linux x86-64. Cada instância de `world.gd` contém o seu relógio, espécies, indivíduos, memórias, marcas e facções. O jogo move os corpos e devolve as posições medidas no passo seguinte.

## Compilar e instalar

Requer Git, CMake 3.22+, Python 3 para a geração dos bindings de godot-cpp e um compilador C++20. A extensão e os testes locais dispensam Rust e Cargo. Na raiz deste módulo, execute os comandos abaixo.

```sh
tools/build.sh
tools/test.sh
tools/install.sh ../../VaelGo
```

O jogo recebe uma cópia de `addons/godot_fauna`. Edite aqui e repita a instalação a cada alteração. Reinicie o editor após substituir a biblioteca. Em outro projeto, ative **Fauna** em **Projeto → Configurações do projeto → Plugins** para editar os cérebros e incluir os ficheiros de dados RON no pacote exportado.

## Exportação para C3D

Após `spawn`, o exportador pode consultar `world.kernel.dispatch({"op":"export_agent","id":id})`. A resposta inclui a definição da espécie, o relatório do agente e o estado do PCG32 em pares de palavras de 32 bits. A consulta preserva a sequência de sorteios. O ficheiro [noetic.h](addons/godot_fauna/noetic.h) partilha o gerador, as curvas de utilidade e o cálculo de medo com o perfil da S31. Recompile a extensão e instale a pasta completa para usar esta operação.

## Primeira simulação

Os cinco exemplos em `kernel/assets` são coelho, javali, ave, veado e humano. No projeto de destino use o caminho local do seu RON. O exemplo abaixo corre neste projeto. O teste [meadow.gd](tests/meadow.gd) reproduz o cenário de integração original durante 46.080 passos.

```gdscript
extends Node2D
const World := preload("res://addons/godot_fauna/world.gd")
var fauna := World.new()
var id := 0

func _ready() -> void:
    fauna.load_brain("res://kernel/assets/rabbit.noetic.ron")
    fauna.features([["Food",[10,0],6], ["Water",[-12,6],4], ["Burrow",[0,-8],0.5]])
    id = fauna.spawn("rabbit", position, {"seed":7, "name":"Clover"})

func _physics_process(delta: float) -> void:
    var frame := {"bodies":[[id,World.plane(position),false,false]]}
    for row: Dictionary in fauna.step(delta, frame):
        if row.target != null:
            position = position.move_toward(Vector2(row.target[0],row.target[1]), row.speed * delta)
```

### Contrato

- `World.plane` projeta Vector3 em XZ e Vector2 em XY. Use metros e segundos. Cada posição enviada ao núcleo é um par numérico. O identificador de um animal é válido apenas no seu mundo.
- `load_brain(path, diet)` lê os esquemas 0 e 1 de Noetic, migra a lista de reações para o grafo atual, verifica referências e ciclos, normaliza os pesos e devolve espécie, estágios, vida, clips, atividades, grafo, avisos e RON canónico. Uma substituição exige retirar primeiro os indivíduos da espécie. A integração inclui o sensor predator e as oito condições de caça, grupo, ferimento e proximidade de recursos.
- `spawn` aceita seed, name, parents, group, seat, age_h, saved, needs, home e radius. `save_learning(id)` devolve uma string para restaurar a idade e a aprendizagem em saved. `remove(id)` elimina o indivíduo. `damage(id, amount, origin)` regista dor, ferimento, claudicação e morte.
- `features` substitui as áreas de interesse por triplos de tipo, centro e raio. Tipos aceites são Food, Water, Burrow, Bush, Tree, Mud, Cover e Home.
- `step` recebe dt e um dicionário opcional. `bodies` contém [id, posição, caminho falhou, em combate com o jogador]. `players` contém [posição, velocidade]. `noises` e `fruit` são listas de posições e `carcasses` contém [posição, grupo que abateu]. O ambiente aceita hour, seconds_per_hour, wind e storm. O relógio interno arranca às 8h com 50 segundos por hora. O pensamento é distribuído a 10 Hz por omissão. A ação e os efeitos ocorrem em cada passo.
- O retorno inclui target, gaze, gait, speed, activity, anim, stage, health, hunger, fear, thirst, fatigue, alpha, role, prey e breath. O sinal `event` publica alarm, bite, ate, damage, challenge e social. A simulação já aplicou os danos entre indivíduos.
- `state(id)` mostra as necessidades, memória, reputação, traços, aprendizagem e facção. `request` expõe ainda agents, extensions, factions, stance, player_act, sandbox e reset. O modo `scheduled` deixa o jogo selecionar e executar a rotina. `scores` fornece os pesos e `complete` comunica uma atividade terminada e o parceiro opcional. Use `leader` com pares de identificador e bónus para eleger o líder de um grupo e `social` para registar uma interação. O pedido `line_burrow` reserva um rato calmo para o transporte de um galho. O jogo assume o trajeto e liberta a reserva em caso de perigo. Veja [o tratamento dos pedidos](native/simulation.cpp).

## Corpos, grupo e habitat em C++

O jogo configura e decide em GDScript. O C++ faz o trabalho de cada tick.

- `FaunaBody` estende `CharacterBody3D`. Faz a viragem, aceleração, separação, gravidade e deslocamento. Longe do foco segue a altura do terreno em vez de colidir, pensa menos vezes e anima em passos maiores. Escreva `steer`, `pace` e `look` em `_think(delta)`. São opcionais `_animate(speed)`, `_moved(delta)` e `_sleep()`. O `delta` de `_think` inclui todo o tempo desde a última decisão. `relaxed` permite pensar menos, `think_rate` fixa um ritmo próprio e `wake()` força uma decisão no próximo tick. `held` em `_think` prende o corpo nesse tick.
- `FaunaMotion` é um recurso com todos os números: distâncias, ritmos em Hz, aceleração, separação, gravidade. Guarde como `.tres`, edite no Inspetor e atribua a `motion`. Cada corpo pode ter o seu.
- `FaunaCrowd` é partilhado pelos corpos. Guarda `focus` (quem é observado), `terrain` (objeto com `height(x, z)` e `depth(x, z)`) e `sheltered`. `refresh` é chamado uma vez por tick, antes do primeiro corpo. `near(at, radius)` devolve os vizinhos ativos.
- `FaunaHabitat` é um recurso que procura pasto, abrigo e margens. `survey` responde na hora. `begin`, `is_ready` e `take` fazem o mesmo numa thread. O terreno precisa de `surface(x, z)` seguro entre threads.
- `begin(dt, inputs)` e `finish()` em `world.gd` correm um passo da simulação numa thread. Não altere as entradas até recolher. Os outros pedidos continuam seguros e esperam pelo passo.

## Autoria e diagnóstico

O painel inferior **Fauna** abre um .noetic.ron, apresenta as reações e os pesos das ligações em árvore e mostra os passos de cada atividade. **Testar aproximação** executa dez segundos em três cópias com personalidades distintas. Use Ctrl+Z no texto. **Gravar** valida antes de substituir o ficheiro e preserva comentários. O painel recusa sobrescrever alterações externas.

Em **Grafo e mapa 2D → Reações**, arraste da saída para criar uma ligação e da entrada para a retirar. Os pesos relativos são redistribuídos para somar 100. Para os ajustar individualmente, edite o texto. O editor verifica a alteração no leitor C++ e recusa modificar listas ambíguas ou com comentários internos. As alterações ficam em memória até carregar em **Gravar**. A posição dos nós é temporária.

Em **Mapa 2D**, escolha o jogador, alimento, água ou abrigo e clique no mapa para o colocar. O botão direito retira o jogador. O ensaio mostra os objetivos, a atividade e o medo de três indivíduos da espécie aberta. É possível pausar, provocar uma tempestade ou reiniciar. Os recursos e posições do ensaio não são gravados. A simulação do mapa usa os dados do RON, sem a dieta e o combate próprios do VaelGo.

O editor gráfico original pode usar os mesmos ficheiros e o protocolo de inspeção. O servidor em [remote.gd](addons/godot_fauna/remote.gd) só arranca por opção explícita em debug, em 127.0.0.1. Aceita rpc.discover, noetic.agents, noetic.agent_state e noetic.extensions. O teste [remote.gd](tests/remote.gd) usa HTTP real e verifica também a recusa de escrita.

### População e edição em 3D

O botão **População** valida a tabela do VaelGo e os ficheiros de cérebro. O limite de animais pode ser alterado no painel. A gravação verifica se o ficheiro mudou no disco. No modo de inspeção ao vivo, o painel lê `fauna.snapshot` da partida local. O jogo precisa de fornecer o callback de população ao servidor.

Em cenas com raiz Node3D, a barra cria [marcas](addons/godot_fauna/site.gd) na posição da seleção ou à frente da câmara. Edite o raio, a quantidade de alimento, a reposição ou os parâmetros de território no inspetor. O editor desenha a área e permite desfazer a criação. O VaelGo lê as marcas ao carregar e descarregar a cena. Outros jogos podem usar o grupo `noetic_sites` e o método `record()`.

**Editor Noetic** abre a ferramenta original numa janela separada. A primeira compilação usa a cópia de Noetic em `../../bevy_extensions/vendor/noetic` ou a indicada por `NOETIC_SRC`. Esta ferramenta opcional usa Bevy. O jogo e o painel nativo funcionam sem ela.

```sh
tools/editor.sh --build
tools/editor.sh --test
tools/editor.sh ../../VaelGo
```

## Como reproduzir a comparação

Execute `tools/parity.sh` após compilar a extensão. São necessários os checkouts irmãos Vael, VaelGo e bevy_extensions. Apenas as ferramentas externas de comparação e autoria usam Cargo. O [gerador](../../VaelGo/tools/export/fauna_reference/src/main.rs) usa o NoeticPlugin de Bevy e os RON originais. O [ensaio Godot](tests/bevy_trace.gd) lê os exemplos locais e os RON instalados no VaelGo. O script recria `.build/bevy-trace.jsonl` e `.build/bevy-groups.jsonl`.

São 4.096 passos a 64 Hz para cada um dos cinco exemplos e dos onze cérebros do Vael. Cada cenário é executado com um agente saudável e, em seguida, com três da mesma espécie. Usam as sementes 7, 8 e 9, pasto, água e toca. O jogador aproxima-se e afasta-se. O Godot recebe as posições medidas e os estímulos do Bevy. O ensaio compara atividade, alvo imediato, objetivo, ameaça, direção do olhar, andamento, velocidade, vida, fome, sede, fadiga e medo com tolerância de 0,00001 para números. A execução só passa com 65.536 observações individuais e 196.608 em grupos, todas sem divergências.

As condições de caça e ferimento ficam inativas nesses cenários. Os testes de papéis de matilha, predação, combate e habitantes têm verificações próprias em [groups.gd](tests/groups.gd) e no VaelGo. A comparação não mede as trajetórias produzidas pelas duas engines de física.

## Origem e cobertura

Os cinco exemplos e os algoritmos portados em [native](native) provêm de [Noetic](https://github.com/Heryk13/noetic) 0.0.5, distribuído sob as licenças [MIT](LICENSE-MIT) e [Apache 2.0](LICENSE-APACHE). O gerador PCG32, as necessidades, os sentidos, a seleção de atividades e as reações seguem o núcleo de referência. As regras de ecologia e percurso têm origem em Vael/src/fauna/wildlife. O Godot reserva o identificador zero para uma criação falhada e o Bevy atribui-o ao primeiro animal. O adaptador compensa a diferença ao distribuir decisões e posicionar seguidores.

A comparação cobre os 16 ficheiros de espécies em cenários controlados. O leitor cobre os formatos de espécie Noetic usados pelo projeto. O [teste de esquema](tests/schema.gd) verifica migração, ciclos, limites e reimportação do texto canónico. A [integração do VaelGo](../../VaelGo/docs/FAUNA.md) descreve as verificações de jogo e os limites da comparação.
