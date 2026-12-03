package ca.bc.gov.nrs.api.v1.endpoints;

import io.agroal.api.AgroalDataSource;
import jakarta.inject.Inject;
import jakarta.ws.rs.GET;
import jakarta.ws.rs.Path;
import jakarta.ws.rs.Produces;
import jakarta.ws.rs.core.MediaType;
import java.sql.SQLException;
import java.util.Map;

/** Smallest useful example of reading from the Oracle listener. Replace with your own queries. */
@Path("/v1/oracle")
public class OracleEndpoint {

  private final AgroalDataSource dataSource;

  @Inject
  OracleEndpoint(AgroalDataSource dataSource) {
    this.dataSource = dataSource;
  }

  /** Runs a query over the (encrypted) connection and returns the database's current timestamp. */
  @GET
  @Path("/time")
  @Produces(MediaType.APPLICATION_JSON)
  public Map<String, String> time() throws SQLException {
    try (var connection = dataSource.getConnection();
        var statement = connection.createStatement();
        var rows = statement.executeQuery("SELECT TO_CHAR(SYSTIMESTAMP) FROM DUAL")) {
      rows.next();
      return Map.of("time", rows.getString(1));
    }
  }
}
