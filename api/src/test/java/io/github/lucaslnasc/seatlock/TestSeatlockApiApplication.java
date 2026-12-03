package io.github.lucaslnasc.seatlock;

import org.springframework.boot.SpringApplication;

public class TestSeatlockApiApplication {

	public static void main(String[] args) {
		SpringApplication.from(SeatlockApiApplication::main).with(TestcontainersConfiguration.class).run(args);
	}

}
