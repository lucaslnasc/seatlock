package io.github.lucaslnasc.seatlock;

import org.junit.jupiter.api.Test;
import org.springframework.modulith.core.ApplicationModules;

class ModularityTests {

    @Test
    void verifiesModuleBoundaries() {
        ApplicationModules.of(SeatlockApiApplication.class).verify();
    }
}
