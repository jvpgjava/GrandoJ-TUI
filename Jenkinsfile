// Pipeline do GrandoJ TUI: build, testes, pacote Linux com checksum e
// smoke de instalacao limpa. Sem Docker e sem segredo embutido: este
// pipeline valida e arquiva o artefato Linux; quem publica a release
// multiplataforma (Linux, Windows, macOS) a cada merge na main e o
// GitHub Actions (.github/workflows/release.yml). Sem publicacao
// duplicada: aqui nao se cria release nem tag.
// Credencial de assinatura/publicacao, quando existir, entra pelo
// cofre do Jenkins (credentials binding), nunca neste arquivo.
//
// Agente principal: qualquer no Linux com cmake/ninja/make/gcc/gettext
// (o Jenkins do projeto roda no no embutido, sem label). macOS e
// Windows sao opcionais, desligados por padrao (parametros abaixo) e
// so rodam onde houver agente com o label correspondente.
// macOS e Windows nativo ainda nao sao validados: as etapas deles so
// compilam e fazem smoke quando um agente real existir e o parametro
// for ligado conscientemente. WSL usa o caminho Linux (tarball/.deb).
pipeline {
    agent any

    options {
        timeout(time: 60, unit: 'MINUTES')
        disableConcurrentBuilds()
        buildDiscarder(logRotator(numToKeepStr: '20'))
        timestamps()
    }

    parameters {
        booleanParam(name: 'VALIDAR_MACOS', defaultValue: false,
            description: 'Compilar e fazer smoke num agente macos (exige agente com esse label)')
        booleanParam(name: 'VALIDAR_WINDOWS', defaultValue: false,
            description: 'Compilar e fazer smoke num agente windows (exige agente com esse label)')
    }

    environment {
        CMAKE_BUILD_TYPE = 'RelWithDebInfo'
        // Build contido para agente modesto; nada de baixar dependencia
        // fora do que o build do projeto ja compila localmente.
        MAKEFLAGS = '-j2'
    }

    stages {
        stage('Checkout') {
            steps {
                checkout scm
                sh 'git rev-parse HEAD && cat VERSION'
                // Checkout pode perder o bit de execucao dos scripts.
                sh 'chmod +x scripts/grandoj/*.sh'
            }
        }

        stage('Build') {
            steps {
                sh 'make -j2 CMAKE_BUILD_TYPE=$CMAKE_BUILD_TYPE'
                sh './build/bin/grandoj --version'
            }
        }

        stage('Testes') {
            steps {
                // Suite propria completa, regressao upstream de api/buffer
                // e unitarios. Agente roda como usuario comum (a suite
                // unitaria tem falhas conhecidas rodando como root).
                sh 'TEST_FILE=test/functional/grandoj/ make functionaltest'
                sh 'TEST_FILE=test/functional/api/buffer_spec.lua make functionaltest'
                // Agente sem o binario hostname: shim local honesto
                // para o unitario upstream que o consulta.
                sh '''
                    mkdir -p .ci-bin
                    printf '#!/bin/sh\ncat /etc/hostname\n' > .ci-bin/hostname
                    chmod +x .ci-bin/hostname
                    PATH="$PWD/.ci-bin:$PATH" make unittest
                '''
            }
        }

        stage('Pacote Linux') {
            steps {
                sh 'scripts/grandoj/package.sh --out dist'
                sh 'cd dist && sha256sum -c SHA256SUMS'
            }
        }

        stage('Smoke de instalacao limpa') {
            steps {
                sh '''
                    set -eu
                    tmp=$(mktemp -d)
                    trap 'rm -rf "$tmp"' EXIT
                    tar -xzf dist/grandoj-*-linux-*.tar.gz -C "$tmp"
                    pkg=$(echo "$tmp"/grandoj-*-linux-*)
                    "$pkg/install.sh" "$tmp/prefixo"
                    "$tmp/prefixo/bin/grandoj" --version
                    echo 'public class Ola {}' > "$tmp/Ola.java"
                    HOME="$tmp/home" "$tmp/prefixo/bin/grandoj" --headless \
                        "$tmp/Ola.java" '+lua assert(vim.fn.filereadable(vim.fn.expand("%")) == 1)' '+qa'
                    "$tmp/prefixo/share/grandoj/uninstall.sh" "$tmp/prefixo"
                    test ! -e "$tmp/prefixo/bin/grandoj"
                '''
            }
        }

        stage('Outras plataformas (opt-in)') {
            parallel {
                stage('macOS') {
                    when { expression { params.VALIDAR_MACOS } }
                    agent { label 'macos' }
                    steps {
                        checkout scm
                        sh 'make -j2 CMAKE_BUILD_TYPE=$CMAKE_BUILD_TYPE'
                        sh './build/bin/grandoj --version'
                    }
                }
                stage('Windows nativo') {
                    when { expression { params.VALIDAR_WINDOWS } }
                    agent { label 'windows' }
                    steps {
                        checkout scm
                        bat 'cmake -B build -DCMAKE_BUILD_TYPE=RelWithDebInfo'
                        bat 'cmake --build build --config RelWithDebInfo -j 2'
                        bat 'build\\bin\\RelWithDebInfo\\grandoj.exe --version'
                    }
                }
            }
        }
    }

    post {
        always {
            archiveArtifacts artifacts: 'dist/*', fingerprint: true,
                allowEmptyArchive: true
        }
        failure {
            echo 'Pipeline falhou: veja o log da etapa; nenhum artefato foi publicado.'
        }
    }
}
