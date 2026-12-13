# Trasferire i preferiti tra client desktop

In una build di questo ramo, apri Preferiti e premi il pulsante con le due frecce verticali. Scegli **Esporta · JSON** e salva il file su un volume fidato. Sul secondo dispositivo apri lo stesso menu e scegli **Aggiungi ai preferiti · JSON**. Controlla il numero di ID aggiunti. Non serve un account.

Il file è in chiaro. Contiene l’alias del dispositivo oppure il nome host, se disponibile. Se mancano entrambi il nome rimane vuoto. Evita di inserire segreti negli alias.

```json
{
  "version": 1,
  "favorites": [
    {"id": "123456789", "name": "Mac mini"},
    {"id": "987654321", "name": "Ufficio"}
  ]
}
```

- Il trasferimento è manuale e aggiuntivo. Per un ID già preferito vince la copia locale. Le rinomine e le rimozioni non si propagano. Un alias locale già presente nella cronologia ha precedenza su quello importato.
- Si accettano ID numerici di 1–16 cifre o personalizzati ASCII di 6–16 caratteri con iniziale alfabetica, lettere, cifre, trattino o underscore. Sono esclusi IP e indirizzi con server esplicito. Usa lo stesso server RustDesk su entrambi i client.
- Il limite è 1 MiB per file e 256 unità UTF-16 per nome. Formati errati, ID duplicati e campi aggiuntivi fanno rifiutare l'intero file. Un preferito non supportato blocca anche l'esportazione.
- Gli ID usano la lista nativa. I nomi importati restano nella preferenza locale `imported-favorite-names-v1` per visualizzare anche dispositivi mai connessi. Nessun campo password o hash fa parte del formato.

## Verifica locale

Dalla cartella `flutter`, dopo aver installato le dipendenze, esegui `dart tool/check_favorites.dart`.

Per il collaudo grafico servono una build desktop del fork e due profili isolati. Importa l'esempio in un profilo vuoto, riavvia e verifica i nomi prima della prima connessione. Rinomina un preferito e importa di nuovo. Verifica zero aggiunte e il nome locale. Rimuovi un ID e verifica che non ricompaia al riavvio. Esporta e controlla che ogni voce contenga solo id e name.

## Google Drive su desktop

L'accesso Google serve solo per i preferiti. Non cambia l'account RustDesk. Il client richiede esclusivamente [drive.appdata](https://developers.google.com/workspace/drive/api/guides/appdata). I dati sono nascosti nell'area privata dell'app, senza cifratura aggiuntiva lato client.

### Configurazione una tantum

1. Nella [console Google Cloud](https://console.cloud.google.com/) seleziona un progetto personale e abilita [Google Drive API](https://console.cloud.google.com/apis/library/drive.googleapis.com).
2. In Google Auth Platform configura nome, contatti e pubblico. Se l'app è esterna in modalità test, aggiungi il tuo account agli utenti di test. In Data Access seleziona solo `https://www.googleapis.com/auth/drive.appdata`.
3. In [Clients](https://console.cloud.google.com/auth/clients) crea un client OAuth 2.0 di tipo Desktop app. Salva il JSON scaricato fuori dal repository. Usa lo stesso progetto OAuth su tutti i computer. Non inviare il file in chat.
4. In Preferiti scegli **Accedi · Google Drive** e seleziona il JSON OAuth del client desktop. Questo file è distinto dal JSON esportato con i dispositivi. Per build personali si possono anche fornire `GOOGLE_DESKTOP_CLIENT_ID` e `GOOGLE_DESKTOP_CLIENT_SECRET` con `--dart-define`. I valori inseriti nella build sono estraibili dal binario.

### Sincronizzazione

Accedi nel browser di sistema e torna all'app. Verifica l'email e il numero di ID in salita e in discesa prima di premere Continua. Annulla non modifica i preferiti. Ripeti sul secondo computer con lo stesso account, quindi sul primo per ricevere le aggiunte del secondo. Cambiare account può copiare i preferiti locali nel nuovo account dopo conferma.

Ogni invio crea un file con i soli nuovi ID e nomi. Ogni sincronizzazione rilegge i file del progetto. Scritture simultanee possono creare duplicati su Drive, riuniti per ID in lettura. Il nome locale prevale. Nessuna eliminazione o rinomina viene propagata. Un ID eliminato solo in locale può tornare alla sincronizzazione seguente. Per azzerare la copia cloud occorre rimuovere i dati nascosti dell'app in Drive. L'esportazione JSON rimane disponibile per il backup.

Il token rimane in memoria fino all'uscita o alla scadenza. **Esci · Google Drive** chiude la sessione locale. Non revoca il consenso Google e non elimina i dati. Al riavvio è necessario accedere di nuovo. Il [flusso OAuth desktop](https://developers.google.com/identity/protocols/oauth2/native-app) usa PKCE, il browser esterno e una porta locale temporanea su 127.0.0.1.

### Test simulato

Dalla cartella `flutter` dopo aver installato le dipendenze, esegui il test con callback locale e richieste Google simulate.

```sh
dart tool/check_drive.dart
```
