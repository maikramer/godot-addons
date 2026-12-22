# godot-addons

Bibliotecas próprias para Godot 4.8, extraídas do Vael. Cada pasta é um projeto Godot completo e independente, com demonstração e testes. O jogo que as usa é o [VaelGo](../VaelGo/README.md).

| Pacote | Nós e classes | O que faz | Código nativo |
| --- | --- | --- | --- |
| [godot-elements](godot-elements/README.md) | `Elements3D` | Céu, calendário, clima, terreno e hidrologia | C++ |
| [godot-fauna](godot-fauna/README.md) | `FaunaKernel` | Cérebros de animais e pessoas (Noetic) | C++ |
| [godot-fence](godot-fence/README.md) | `Fence3D` | Cercas, portões e cordas | C++ |
| [godot-flora](godot-flora/README.md) | Floresta e árvores | Árvores que crescem, caem e rebrotam | C++ |
| [godot-fluid](godot-fluid/README.md) | `FluidDomain3D`, `ShallowWater3D`, `FluidBuoyancy3D` | Água 3D e águas rasas | C++ |
| [godot-grass](godot-grass/README.md) | `GrassField3D`, `GrassScatter` | Relva, flores, espigas, vento e pisoteio | C++ e shader Godot |
| [godot-puppet](godot-puppet/README.md) | `Puppet3D` | Ragdoll ativo para humanoides | C++ |

## Estrutura comum

- `addons/godot_<nome>/`: a única parte que vai para o jogo.
- `native/` contém o código C++ e a integração via godot-cpp. Os scripts de jogo e do editor usam GDScript.
- `tests/`, `demo/`, `docs/`: testes, demonstração e documentação.
- `tools/build.sh` compila. `tools/install.sh <projeto>` copia o addon para um jogo.
- `.build/` e `.godot/` são caches fora do git e podem ser apagados.
- Imagens e dados binários usam Git LFS. Clone este repositório ao lado do VaelGo, com o nome `godot-addons`.

## Regras de edição

- Edite aqui, nunca em `VaelGo/addons/godot_*`. Essas pastas são cópias que `install.sh` substitui.
- Nada do VaelGo entra num pacote. O que é próprio do jogo fica em `VaelGo/game/`, `elements/`, `flora/` e `fences/`.
- `VaelGo/tools/build.sh` compila e instala todos os pacotes.
- Bibliotecas de terceiros, como a LimboAI, ficam só em `VaelGo/addons/`. A lista está em [GAME.md](../VaelGo/docs/GAME.md).
