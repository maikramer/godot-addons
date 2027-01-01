# godot-fluid

Módulo experimental para o Godot 4.8, com demonstração independente e integração no VaelGo. C++20 via GDExtension para a física, GDScript para os nós e shaders espaciais para a superfície. A compilação disponível é Linux x86-64.

## Abrir o canal de ensaio

Execute `godot` nesta pasta ou abra `project.godot` e pressione F5. A entrada fornece 10 m³/s. A água desce pelos degraus e contorna a comporta laranja. Observe a mudança do escoamento ao pressionar **G**. **Espaço** liga ou desliga a entrada, **P** pausa e **R** reinicia.

![Canal com a comporta baixa](docs/canal.png)

## Recompilar e instalar

Com Git, CMake 3.22+, Python 3 e compilador C++20, feche as instâncias que carregaram as bibliotecas e execute na raiz do módulo.

```sh
tools/build.sh
godot --headless --import
tools/install.sh ../../VaelGo
```

O script fixa o godot-cpp 10.0.1-stable pelo commit. A instalação copia os scripts, os identificadores, a biblioteca e a licença para `addons/godot_fluid` do destino. Altere o código neste projeto e reinstale. O destino relativo é resolvido a partir da raiz de godot-fluid.

## Integrar em outra cena

- **FluidDomain3D** representa um cubo de lado `side * cell_size` em metros. Use escala unitária e eixo Y para cima. A origem local é o canto mínimo. Configure as dimensões antes de adicionar à árvore. As propriedades de frequência e pausa podem mudar em execução.
- **FluidBuoyancy3D** é filho de um RigidBody3D. Atribua o domínio, o volume deslocado em m³ e os pontos locais de amostragem. A aproximação de empuxo e arrasto aplica uma reação à água. Para obstruir o fluxo, inclua o objeto no campo sólido.
- **ShallowWater3D** recebe `initialize(lado, passo, leito, estado, bordas_fixas)`. Cada posição do estado é um Vector3 com profundidade em metros e velocidade em X e Z em m/s. Índice `z * lado + x`. Bordas fixas mantêm o estado inicial no contorno. As outras refletem o fluxo. Use `grid.set_bed` para modificar o fundo, `grid.add_water` para fornecer ou retirar volume e `grid.sample` para consultar.

Exemplo mínimo de um volume fechado com uma fonte

```gdscript
extends Node3D

func _ready() -> void:
    var pool := FluidDomain3D.new()
    pool.open_edges = false
    add_child(pool)
    pool.set_source(0, Vector3(3, 7, 8), Vector3(.4, .3, 1), Vector3(3, 0, 0), 2.)
    await get_tree().create_timer(3.).timeout
    pool.set_source(0, Vector3(3, 7, 8), Vector3.ZERO, Vector3.ZERO, 0.)
```

O domínio 3D aceita até 32 fontes. `set_boundary` recebe distâncias com sinal em metros, negativas nos sólidos, em uma grade de (side + 1)³ pontos com X variando primeiro, depois Y e Z. `push_water` aplica variação de velocidade local. As chamadas entram no próximo passo. Consuma `metrics` pelo sinal `stepped`. Acesse o solver diretamente apenas durante `before_step` com o worker parado.

## Modelo e limites

A referência é [bevy-fluid, revisão usada pelo Vael](https://github.com/pleahmacaka/bevy-fluid/tree/2bfa8d7d593a9550af75ccaf99ea0fa490ca0f99), em especial liquid_ref e bevy_fluid_wave. A adaptação de líquidos em C++ usa APIC em grade MAC, projeção iterativa de pressão e subpassos. A superfície vem da densidade das partículas. A malha de águas rasas usa volumes finitos, fluxo de Rusanov, reconstrução hidrostática e passo limitado pela velocidade de propagação.

A simulação é CPU. O trabalho 3D e a reconstrução rodam no WorkerThreadPool. A grade rasa roda em C++ na thread principal. A GPU renderiza a malha. Resolução grosseira pode perder filetes finos. Ao atingir o limite de partículas ou encontrar uma fonte dentro de um sólido, a vazão efetiva pode cair. Os contadores registram o volume aceito. Gases, oceano FFT e computação de fluidos na GPU ficam fora desta versão.

## Exportação C3D

O passo de águas rasas fica em `addons/godot_fluid/shallow_step.h`. A extensão e o exportador usam o mesmo cálculo com memória fornecida por cada destino. O instalador inclui esse cabeçalho. No perfil S31 com estado inicial, o C3D usa 9 × 9 células com até quatro subpassos a 30 Hz. A simulação tridimensional de partículas permanece no Godot.

## Verificação

```sh
godot --headless -s tests/solver.gd
godot --headless -s tests/buoyancy.gd
godot --rendering-driver vulkan -s tests/render.gd
```

Os testes verificam transporte, colisão, balanço de massa, lago em repouso, ruptura de barragem e resposta do corpo e do fluido. O último gera `.build/channel.png`.

Créditos em [LICENSE.bevy-fluid](LICENSE.bevy-fluid). As tabelas de células são de Eric Lengyel, [Transvoxel](https://transvoxel.org/), [fonte original](https://github.com/EricLengyel/Transvoxel/blob/51a494f03c5b024cd153b596bcc7152eb3cc93a6/Transvoxel.cpp).

Se apagar o cache `.godot`, rode `tools/build.sh` antes da primeira importação. O script prepara a lista das extensões em um cache novo. Sem essa lista, o Godot 4.8 desta máquina abortou ao encerrar a primeira importação headless.
