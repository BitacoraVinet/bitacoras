# Bitácoras con login propio (Supabase)

Flujo: el administrador (crodriguez@vinet.co.cr) escribe un correo en el engranaje ⚙ → a esa persona le llega una invitación → abre el enlace, crea su contraseña → ingresa con correo y contraseña.

## Archivos
- `index.html`: la página (login, creación de contraseña, "olvidé mi contraseña", botón Salir).
- `setup.sql`: tablas y permisos de la base de datos.
- `functions/invitar/index.ts`: función que envía las invitaciones (solo el administrador).

## Pasos (unos 20 minutos)

**1. Crear el proyecto.** En supabase.com cree un proyecto gratuito.

**2. Base de datos.** SQL Editor → New query → pegue `setup.sql` → Run.

**3. Cuenta del administrador.** Authentication → Users → Add user → Create new user con `crodriguez@vinet.co.cr` y una contraseña, marcando "Auto Confirm User".

**4. Registro cerrado.** Authentication → Sign In / Providers → Email: desactive "Allow new users to sign up" (así solo entra quien invite el administrador). Deje activo "Confirm email".

**5. Correo (importante).** Authentication → Emails → SMTP Settings → Enable custom SMTP. El correo que trae Supabase solo envía a miembros de su propia organización y con límite, por eso necesita un SMTP propio (el correo de vinet.co.cr si TI se lo permite, o un servicio como Resend o Brevo). Sin esto las invitaciones no llegan.

**6. Función de invitar.** Con la CLI de Supabase (`npm i -g supabase`):
```
supabase login
supabase link --project-ref SU_REF
supabase functions deploy invitar
```
(Alternativa sin instalar nada: Edge Functions → Deploy a new function → pegue el contenido de `functions/invitar/index.ts` con el nombre `invitar`.)

**7. Claves en la página.** Project Settings → API. En `index.html` reemplace:
- `PEGUE_AQUI_LA_URL_DE_SUPABASE` → Project URL
- `PEGUE_AQUI_LA_CLAVE_ANON` → clave `anon public`

(La clave anon puede ir en la página; la protección está en los permisos del paso 2. Nunca pegue la `service_role`.)

**8. Publicar la página.** Suba la carpeta a Netlify (Add new site → Deploy manually → arrastre la carpeta). Luego, en Supabase: Authentication → URL Configuration → ponga la dirección de Netlify en **Site URL** y en **Redirect URLs**. Sin esto los enlaces de invitación no abren bien la página.

**9. Probar.** Ingrese como administrador, abra ⚙, invite un correo suyo y siga el enlace.

## Notas
- Permisos: "Puede anotar y editar" (editor) y "Solo lectura" (lector). Se aplican en la base de datos, no solo en pantalla.
- Quitar a alguien en ⚙ le quita el acceso a los datos; si quiere eliminar también su cuenta: Authentication → Users → Delete.
- Los registros guardados en la versión anterior no se pasan solos: descargue el CSV de cada historial y se cargan con Table Editor → Import, o pídame que los convierta.
- Pruebe con un correo antes de invitar a todos; yo no pude probarla con sus claves.
