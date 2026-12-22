# godot-fence

Cercas procedurais para Godot 4.8 em Linux x86-64. A classe `Fence3D` é um `Path3D` editável. O projeto inclui o gerador, materiais, uma galeria interativa e testes. Funciona sem Vael e sem Bevy.

![As dez predefinições no Godot](docs/modelos.png)

## Executar

Requer CMake 3.22+, Git, C++20. O primeiro build baixa a revisão de godot-cpp fixada em `tools/build.sh`.

```sh
tools/build.sh
godot --headless --import
godot
```

Na galeria, escolha um modelo com **1–9** ou **0** e percorra com as setas. Use **Espaço** para mover o portão, arraste com o botão esquerdo para girar, use a roda para aproximar e **Esc** para voltar ao conjunto. Abra `demo/showcase.tscn` no editor para editar os exemplos.

Para instalar em outro projeto, execute `tools/install.sh ../../VaelGo` e importe o destino com o Godot. O script substitui a cópia em `addons/godot_fence`. Mantenha os fontes aqui. Feche o editor que usa a extensão antes de recompilar.

## Autoria

Adicione um nó **Fence3D**. Mova ou acrescente pontos usando as ferramentas de Path3D no viewport. Cada par de pontos forma um trecho reto, sem interpolar as alças Bézier. Para fechar um perímetro, ative **Closed** e use pelo menos três pontos distintos. Mantenha a escala uniforme e gire pelo eixo Y. A cena grava a curva e as opções. Malhas e corpos são temporários.

| Campo | Uso |
| --- | --- |
| `style` | `pasture_rail`, `paddock_3rail`, `plank_board`, `picket`, `palisade`, `wattle`, `lattice`, `crossbuck`, `rope`, `gate` |
| `follow` | `terrain` consulta `ground.call(x, z)` em coordenadas globais. Sem chão ou em `points`, usa Y da curva. |
| `collider` | `segment` cria caixas por vão, `posts` só nos postes e `none` desliga a colisão. |
| `overrides` | Dicionário com `height`, `spacing`, `rails`, `boards`, `board_length` como par de números, `kind`, `material` ou `seed`. Medidas em metros. |
| `open_degrees` | De 0 a 150 graus. O portão recebe dois pontos. O primeiro fica no lado da dobradiça. |
| `simulate_ropes` | Verlet até 14 m da câmera, transição para vento no shader até 22 m. |
| `active` | Ativa ou libera a geometria em tempo de execução. `auto_build` define o valor inicial. |

```gdscript
var fence := Fence3D.new()
fence.name = "Pomar"
fence.style = "picket"
fence.overrides = {"spacing": 2.4, "height": 1.15}
fence.curve = Curve3D.new()
for point in [Vector3.ZERO, Vector3(8,0,0), Vector3(8,0,5)]:
    fence.curve.add_point(point)
add_child(fence)
await fence.rebuilt
```

Chame `refresh()` depois de mudar o terreno ou alterar uma entrada do dicionário em código. O sinal `rebuilt` indica que a geração terminou. Confira `problem` e `posts` para diagnosticar. Use `swing(102.0, 0.55)` para animar um portão. Para o vento e o contato das cordas, passe um vetor XZ em m/s e a posição global dos pés a `Fence3D.Materials.move_ropes(vento, jogador)`.

## Implementação e limites

O núcleo C++ em `native/layout.cpp` gera os vãos e `native/geometry.hpp` extruda as peças. A variação de acabamento usa um gerador determinístico próprio do port. As peças podem diferir do Bevy para a mesma semente. A ponte em `native/bindings.cpp` copia os buffers em ArrayMesh com tangentes, cores, UV e índices no sentido horário. Os nove conjuntos WebP são do pool de madeira e cânhamo do Vael. As constantes dos estilos estão em `native/layout.hpp`.

A simulação visual das cordas recebe vento e um personagem. As caixas de colisão do vão ficam fixas. A folha do portão usa um corpo animado independente. O gerador limita o tamanho de cada pedido a 512 vãos, 32 m de espaçamento e 16 m de altura. Divida linhas maiores. A integração com o VaelGo está em [Cercas](../../VaelGo/docs/FENCES.md).

## Testar

```sh
godot --headless -s tests/fence.gd
godot --rendering-driver vulkan -s tests/render.gd
```

O último comando salva capturas em `.build/sample*.png`.
