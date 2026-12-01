/**
 * @description Solo para pruebas. Un despliegue no da permiso de campo a ningún perfil, así que las pruebas le asignan
 * al usuario que corre el permission set Encuesta_Calidad_Editor y luego corren dentro de `System.runAs(actual())`,
 * que hace que los permisos recién asignados se apliquen. Sin esto, las pruebas fallan en una org donde los campos
 * son nuevos ("fields being inaccessible" / "No such column").
 */
@IsTest
public class EncuestaTestAcceso {
    /** El usuario que corre, para usarlo con System.runAs y refrescar sus permisos. */
    public static User actual() {
        return new User(Id = UserInfo.getUserId());
    }

    public static void asignar() {
        Id usuario = UserInfo.getUserId();
        List<PermissionSet> ps = [SELECT Id FROM PermissionSet WHERE Name = 'Encuesta_Calidad_Editor' LIMIT 1];
        if (ps.isEmpty() || ![SELECT Id FROM PermissionSetAssignment WHERE AssigneeId = :usuario AND PermissionSetId = :ps[0].Id].isEmpty()) {
            return;
        }
        System.runAs(actual()) {
            insert new PermissionSetAssignment(AssigneeId = usuario, PermissionSetId = ps[0].Id);
        }
    }
}