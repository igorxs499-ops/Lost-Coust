extends GutTest

const Transition := preload("res://scripts/TransicaoAquatica.gd")

var transition: Transition


func before_each() -> void:
	transition = Transition.new()


func test_onda_breve_nao_inicia_natacao() -> void:
	assert_false(transition.confirm_entry(0.10, 1.30, 1.30, 1.15, true))
	assert_false(transition.confirm_entry(0.02, 1.30, 1.15, 1.00, true))
	assert_false(transition.confirm_entry(0.10, 1.30, 1.30, 1.15, true))


func test_profundidade_persistente_inicia_natacao() -> void:
	assert_false(transition.confirm_entry(0.10, 1.30, 1.30, 1.15, false))
	assert_true(transition.confirm_entry(0.10, 1.30, 1.30, 1.15, false))


func test_saida_da_natacao_exige_apoio_continuo() -> void:
	assert_false(transition.confirm_exit(0.15, 0.95, 0.95, true))
	assert_false(transition.confirm_exit(0.15, 0.95, 0.95, false))
	assert_false(transition.confirm_exit(0.15, 0.95, 0.95, true))
	assert_true(transition.confirm_exit(0.10, 0.95, 0.95, true))


func test_faixa_de_histerese_preserva_modo_atual() -> void:
	assert_false(transition.confirm_entry(0.30, 1.12, 1.12, 1.05, false))
	assert_false(transition.confirm_exit(0.30, 1.12, 1.12, true))
