# Godot Puppet

Ragdoll ativo para humanoides com a física Jolt integrada no Godot 4.8. `Puppet3D` é um `SkeletonModifier3D` que recebe a animação, calcula as reações físicas e devolve a pose aos ossos. Um golpe leve pode mover o ombro enquanto os pés continuam a andar. Um empurrão forte pode exigir passos, apoio na parede ou uma queda seguida de recuperação.

![Cena de ensaio com o manequim articulado](docs/sandbox.png)

## Executar

A compilação e o binário cobrem Linux x86-64. Para compilar, use Git, Godot 4.8, CMake 3.22+ e um compilador C++20. Na primeira execução, o script descarrega a revisão fixa de `godot-cpp` e confirma o identificador do commit.

```sh
tools/build.sh
godot --path .
tools/test.sh
tools/install.sh ../../VaelGo
```

Em **Project Settings → Physics → 3D → Physics Engine**, selecione **Jolt Physics** e reinicie o editor. O projeto de demonstração e o VaelGo já incluem essa definição.

Com o ZIP Linux já compilado, extraia a pasta fora do projeto e execute `bash tools/install.sh /caminho/do/projeto` com o editor fechado. O script acrescenta o caminho da extensão à lista local antes do primeiro arranque. Na versão 4.8 testada, copiar somente a pasta do addon para um projeto novo causou uma falha ao fechar a primeira importação.

O instalador copia `addons/godot_puppet` para um projeto Godot existente. Reinicie o editor depois de atualizar a biblioteca nativa. Edite o módulo aqui e repita a instalação. O projeto de destino só precisa do addon compilado.

Na [cena de ensaio](sandbox.tscn), use **1–5** para empurrar, **B** para esbarrar, **H/C/U/L** para golpes, **T** para uma rasteira, **J** para largar o boneco de quatro metros, **K/R** para matar e levantar, **G** para ver os sensores e **Espaço** para recomeçar. Clique numa parte do corpo para acertar no colisor físico. Arraste com o botão direito para rodar a câmara e use a roda para aproximar.

## Ligar um modelo

1. Adicione `Puppet3D` como filho direto do `Skeleton3D`. O modificador recebe a pose de `AnimationPlayer` ou `AnimationTree`. O controlo `influence` do Godot regula o resultado visual.
2. Escolha em **Motion Root** o antepassado a reposicionar na recuperação, normalmente o `CharacterBody3D`. Sem essa referência, o próprio esqueleto é reposicionado. Suspenda a locomoção do controlador enquanto `busy()` for verdadeiro.
3. Use **Validar esqueleto** no inspetor para ver os 16 ossos selecionados. O reconhecimento inclui UE, Mixamo e a nomenclatura de `SkeletonProfileHumanoid`. Pode atribuir o `BoneMap` da importação a **Humanoid Map** ou indicar em **Bone Map** os nomes do modelo e os seus equivalentes UE. As substituições explícitas têm precedência.
4. Atribua um [PuppetProfile](addons/godot_puppet/profile.gd) para ajustar massa, força, assistência, atrito, camadas, ativação muscular, reações e recuperação. As definições são lidas na montagem. Para recarregar um perfil, use `release()` e envie o próximo comando.

```gdscript
extends CharacterBody3D

@export var skeleton: Skeleton3D
var body := Puppet3D.new()

func _ready() -> void:
    body.profile = PuppetProfile.new()
    body.motion_root = self
    body.start_mounted = false
    body.release_after = 3.0
    skeleton.add_child(body)

func hit_from(source: Vector3) -> void:
    var impulse := (global_position - source).normalized() * 18.0
    body.hit(Puppet3D.Part.SPINE_UPPER, impulse, null, Puppet3D.HitKind.BLUNT)

func _physics_process(_delta: float) -> void:
    if not body.busy():
        move_and_slide()
```

## API

Os impulsos usam N·s, os tempos segundos e as posições coordenadas globais em metros. Os comandos são enfileirados. Na montagem o primeiro impulso é aplicado de imediato. Os contactos chegam após o primeiro passo da física.

| Operação | Efeito |
|---|---|
| `hit(part, impulse, point, kind)`, `impulse(part, force, point)` | Golpe anatómico. O ponto é opcional. Tipos `BLUNT`, `SLASH`, `PIERCE`, `BLAST`. |
| `contact(hint, impulse, point, kind, can_stagger)` | Resolve o membro mais próximo do contacto. Pode restringir a uma reação parcial. |
| `body_rid(part)` | Devolve o RID nativo do segmento, válido apenas enquanto estiver montado. Use-o com `PhysicsServer3D` durante o passo de física. O addon gere a sua libertação. |
| `intersect_ray(from, to)` | Primeira interseção com os colisores atuais deste corpo, incluindo os fechos convexos de queda. Devolve `part`, `point`, `normal` e `distance`, ou um dicionário vazio. |
| `bump(part, impulse, source)`, `guard(side, impulse)`, `trip(side, impulse)` | Esbarrão com olhar, defesa sem ferida e rasteira. Lados em `BodySide`. |
| `push(impulse)`, `gaze(point, duration)` | Empurrão pelo tronco ou atenção orientada. |
| `activate()`, `fall()`, `kill()`, `revive()`, `get_up()` | Equilíbrio livre, queda, morte progressiva e recuperação. `getup_delay < 0` exige ordem de recuperação. |
| `start_behavior(name, options)`, `stop_behavior(name)` | Controlo explícito. Os reflexos podem reativar um comportamento necessário ao estado atual. |
| `release()` | Desmonta os corpos e devolve a pose à animação. Qualquer comando volta a montar. Use ao teleportar. |
| `info`, `mode`, `mounted`, `busy()`, `inspect_rig()` | Estado, corpo ativo, autoridade da física e resolução dos ossos. |

Os comportamentos são `body_balance`, `stagger_fall`, `hit_reaction`, `bump_reaction`, `wall_brace`, `reach_for_wound`, `arms_windmill`, `catch_fall`, `physical_getup`, `body_writhe` e `relax`. As opções incluem `part`, `kind`, `impulse` (direção), `severity`, `point` (local para a ferida), `duration` e `face_up`. A defesa usa `guard()`.

Sinais disponíveis em [puppet.gd](addons/godot_puppet/puppet.gd) — `mode_changed`, `body_impact`, `step_taken`, `wall_braced`, `tripped`, `getting_up`, `root_moved`, `sampled` e `failed`. Em `getting_up(face_up)` pode tocar o clip de costas ou de barriga. Ao receber `root_moved`, a transformação já foi aplicada.

## Diagnóstico e aprendizagem

`debug_draw` desenha os segmentos, contactos, centro de massa e de pressão, área de apoio, ponto de captura, momento angular, forças, olhar e parede. `detailed_state` expõe os dados em `info.detail` mesmo sem desenho. `observe` acrescenta `obs` e `drive`. `start_recording("user://ensaio.jsonl")` e `stop_recording()` gravam uma amostra por passo com tempo, personagem, modo, 353 valores observados e 16 comandos articulares.

`set_action(residual, stiffness, priority)` recebe 16 vetores de rotação eixo-ângulo em radianos na ordem de `Part` e cinco multiplicadores de rigidez (tronco, braço esquerdo, braço direito, perna esquerda, perna direita). A ação fica ativa até à substituição ou `stop_behavior("policy")`. Uma política em GDScript pode ler `sampled` e devolver a ação para o passo seguinte. Não há rede treinada incluída.

## Arquitetura e limites

A [GDExtension em C++20](native/bindings.cpp) recebe os dados diretamente do GDScript através de `godot-cpp`. O controlador adapta os algoritmos de `bevy_extensions/crates/bevy_ext_puppet` na revisão `b0beb230bd815a559d7d42f8756b9e1a8e5acc7b`, sob MIT ou Apache-2.0. Cada `World3D` tem um `PuppetKernel` e cada personagem mantém o seu próprio estado.

- [Rig](native/rig.hpp) associa os ossos, distribui a massa e escolhe os pontos extremos da malha para o Godot construir os fechos convexos.
- [Sensores](native/sense.hpp) leem o bloco de física, calculam o polígono de apoio e o ponto de captura e produzem as 353 observações.
- [Comportamentos](native/behaviour.hpp) tratam dos comandos, da memória dos golpes e das transições.
- [Controlo](native/drive.hpp) resolve os alvos da cinemática inversa e os motores articulares, aplica forças de equilíbrio e mistura a pose física com a animação.

A [ponte de física](addons/godot_puppet/jolt.gd) cria 16 corpos rígidos, 15 juntas anatómicas de seis graus de liberdade e duas molas de orientação dos pés no mesmo `World3D` que o cenário. Jolt integra os movimentos e resolve as colisões, o atrito e os limites. Os contactos com objetos móveis transferem impulso diretamente. O controlo lê os pontos e impulsos de contacto, o tensor de inércia, as velocidades e a gravidade local da bacia. Cada passo devolve forças e alvos angulares com limites de binário. A fadiga estima o esforço pelo binário solicitado ao motor.

- O passo de controlo acompanha a física do Godot. Os testes usam 60 Hz. Cada espaço recebe em lote as poses, velocidades, inércias e contactos dos seus personagens.
- A camada 31 identifica os membros. Os antepassados físicos e os corpos em `exclude_bodies` são excluídos por personagem. Use `collision_filters` e `collision_memberships` no perfil para definir as restantes interações. A opção `self_collision` permite o contacto entre segmentos, preservando exceções para juntas e partes que já se sobrepõem em repouso.
- `fit_skin` lê pesos de quatro ou oito influências de malhas acessíveis no CPU. Em queda, as formas convexas de contacto seguem o volume da pele. Partes sem dados suficientes mantêm o colisor anatómico. O alvo são bípedes com os 16 segmentos e escala não degenerada.
- `tools/test.sh` executa os [testes matemáticos em C++](tests/math.cpp), a importação, a demonstração, os [contratos da extensão](tests/kernel.gd), os [testes de integração](tests/integration.gd) e os [ensaios de recuperação e física nativa](tests/native.gd). Um caminho absoluto de GLB como argumento acrescenta o ensaio de malha e animação. A validação cobre comportamentos, sinais e formatos de dados. As trajetórias e os tempos de contacto podem variar em relação à implementação de referência, em especial nos passos e nas quedas. `tools/test_package.sh` cria o ZIP e instala-o duas vezes num projeto temporário para validar a instalação e o arranque.
- A integração com o jogo está em [VaelGo](../../VaelGo/docs/PUPPET.md).
