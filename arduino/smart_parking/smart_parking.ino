
/*
 * SMART PARKING - ISET Bizerte
 * Arduino Uno - 3 PIR movement sensors
 *
 * Sensor A1 -> D2
 * Sensor A2 -> D3
 * Sensor A3 -> D4
 *
 * VCC -> 5V
 * GND -> GND
 *
 * Serial communication: 9600 baud
 */

#define NB_PLACES 3

const int PIR_PINS[NB_PLACES] = {2, 3, 4};

#define CALIBRAGE_MS 30000UL
#define VERROU_PLACE_MS 2000UL
#define PERIODE_RAPPORT 2000UL

int slotOccupe[NB_PLACES] = {0, 0, 0};
int pirPrecedent[NB_PLACES] = {0, 0, 0};

unsigned long dernierBascule[NB_PLACES] = {0, 0, 0};
unsigned long dernierRapport = 0;

int placesLibres = NB_PLACES;


// Calculate available parking spaces
void compterPlaces()
{
    placesLibres = 0;

    for (int i = 0; i < NB_PLACES; i++)
    {
        if (slotOccupe[i] == 0)
        {
            placesLibres++;
        }
    }
}


// Send an event when a parking space changes
void envoyerEvenement(int place)
{
    Serial.print("{\"event\":\"place\",\"place\":");
    Serial.print(place + 1);

    Serial.print(",\"occupee\":");
    Serial.print(slotOccupe[place]);

    Serial.println("}");
}


// Read the three PIR sensors
void lireCapteurs()
{
    for (int i = 0; i < NB_PLACES; i++)
    {
        int mouvement = digitalRead(PIR_PINS[i]);

        if (mouvement == HIGH &&
            pirPrecedent[i] == LOW &&
            millis() - dernierBascule[i] >= VERROU_PLACE_MS)
        {
            dernierBascule[i] = millis();

            // Toggle: free <-> occupied
            slotOccupe[i] = !slotOccupe[i];

            envoyerEvenement(i);
        }

        pirPrecedent[i] = mouvement;
    }

    compterPlaces();
}


// Send complete parking status
void envoyerRapport()
{
    Serial.print("{\"libres\":");
    Serial.print(placesLibres);

    Serial.print(",\"places\":[");

    for (int i = 0; i < NB_PLACES; i++)
    {
        Serial.print(slotOccupe[i]);

        if (i < NB_PLACES - 1)
        {
            Serial.print(",");
        }
    }

    Serial.println("]}");
}


// Arduino initialization
void setup()
{
    Serial.begin(9600);

    for (int i = 0; i < NB_PLACES; i++)
    {
        pinMode(PIR_PINS[i], INPUT);
    }

    Serial.println("Calibration des capteurs...");

    delay(CALIBRAGE_MS);

    for (int i = 0; i < NB_PLACES; i++)
    {
        pirPrecedent[i] = digitalRead(PIR_PINS[i]);
    }

    compterPlaces();

    Serial.println("SMART PARKING READY");

    envoyerRapport();

    dernierRapport = millis();
}


// Main program
void loop()
{
    lireCapteurs();

    if (millis() - dernierRapport >= PERIODE_RAPPORT)
    {
        dernierRapport = millis();

        envoyerRapport();
    }
}
