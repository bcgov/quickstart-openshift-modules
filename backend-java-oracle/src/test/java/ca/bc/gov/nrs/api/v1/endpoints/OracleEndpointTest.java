package ca.bc.gov.nrs.api.v1.endpoints;

import static io.restassured.RestAssured.given;
import static org.hamcrest.Matchers.notNullValue;

import io.quarkus.test.junit.QuarkusTest;
import org.junit.jupiter.api.Test;

@QuarkusTest
class OracleEndpointTest {

  @Test
  void timeIsReadFromOracle() {
    given().when().get("/v1/oracle/time").then().statusCode(200).body("time", notNullValue());
  }

  @Test
  void readinessChecksDatabase() {
    given().when().get("/q/health/ready").then().statusCode(200);
  }
}
